import Foundation

/// `profiles.json` plus one `history-<id>.json` per profile, in the app-private history directory (D11;
/// never uploaded or synced). Changes need an open `ParentGate`. Every write replaces a whole file atomically.
///
/// The first load with profiles creates the default profile. If there is a history from before profiles
/// (`history.json`), it is copied into the default profile's file before the profiles list is written and
/// only then renamed to `history.json.migrated`, so a load cut short copies it again and nothing is lost.
public struct ProfileStore: Sendable {
    public struct State: Sendable, Equatable {
        public var profiles: [Profile]
        /// The name an unreadable profiles list was kept as; the list was rebuilt from the history files.
        public var setAsideAs: String?
        /// This load moved the history from before profiles into the default profile.
        public var migrated: Bool
    }

    public let directory: URL
    private let protect: @Sendable (URL) throws -> Void

    public init(directory: URL, protect: @escaping @Sendable (URL) throws -> Void = { _ in }) {
        self.directory = directory
        self.protect = protect
    }

    public var profilesURL: URL { directory.appending(path: "profiles.json") }
    public var legacyHistoryURL: URL { directory.appending(path: "history.json") }

    public func historyURL(for id: String) -> URL {
        directory.appending(path: "history-\(id).json")
    }

    public func load() throws -> State {
        try prepare()
        let fm = FileManager.default
        if fm.fileExists(atPath: profilesURL.path) {
            do {
                return State(
                    profiles: try Profiles.decode(Data(contentsOf: profilesURL)), setAsideAs: nil, migrated: false)
            } catch {
                let existing = Set((try? fm.contentsOfDirectory(atPath: directory.path)) ?? [])
                let aside = HistoryFile.asideName(for: profilesURL.lastPathComponent, existing: existing)
                try fm.moveItem(at: profilesURL, to: directory.appending(path: aside))
                let recovered = recover()
                try write(recovered)
                return State(profiles: recovered, setAsideAs: aside, migrated: false)
            }
        }
        let migrated = fm.fileExists(atPath: legacyHistoryURL.path)
        if migrated {
            let target = historyURL(for: Profiles.defaultId)
            try? fm.removeItem(at: target)
            try fm.copyItem(at: legacyHistoryURL, to: target)
        }
        let list = [
            Profile(
                id: Profiles.defaultId, nickname: Profiles.defaultNickname, picture: Profiles.defaultPicture,
                mode: .adult, dailyGoalMinutes: Profiles.adultGoalMinutes)
        ]
        try write(list)
        if migrated {
            // The copy is in place and listed; the old file is only a backup now.
            let backup = directory.appending(path: "history.json.migrated")
            try? fm.removeItem(at: backup)
            try? fm.moveItem(at: legacyHistoryURL, to: backup)
        }
        return State(profiles: list, setAsideAs: nil, migrated: migrated)
    }

    /// Adds a profile and returns the new list and the profile.
    public func create(
        nickname: String, picture: String, mode: Profile.Mode, gate: ParentGate, atMs now: Int64
    ) throws -> (profiles: [Profile], created: Profile) {
        try requireOpen(gate, now)
        let id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        let list = try Profiles.adding(to: current(), id: id, nickname: nickname, picture: picture, mode: mode)
        try write(list)
        return (list, list.last!)
    }

    public func change(
        id: String, nickname: String, picture: String, mode: Profile.Mode, gate: ParentGate, atMs now: Int64
    ) throws -> [Profile] {
        try requireOpen(gate, now)
        let list = try Profiles.changing(current(), id: id, nickname: nickname, picture: picture, mode: mode)
        try write(list)
        return list
    }

    /// Deletes a profile and its practice history. The list is written first, so a failure part-way
    /// leaves at most an unlisted history file, never a listed profile without its history.
    public func delete(id: String, gate: ParentGate, atMs now: Int64) throws -> [Profile] {
        try requireOpen(gate, now)
        let list = try Profiles.removing(current(), id: id)
        try write(list)
        try? FileManager.default.removeItem(at: historyURL(for: id))
        return list
    }

    private func requireOpen(_ gate: ParentGate, _ now: Int64) throws {
        guard gate.isOpen(atMs: now) else { throw ProfileError.parentGateClosed }
    }

    private func current() throws -> [Profile] {
        try prepare()
        return try Profiles.decode(Data(contentsOf: profilesURL))
    }

    private func write(_ list: [Profile]) throws {
        try prepare()
        #if os(iOS)
            try Profiles.encode(list).write(to: profilesURL, options: [.atomic, .completeFileProtection])
        #else
            try Profiles.encode(list).write(to: profilesURL, options: .atomic)
        #endif
    }

    /// Profiles for the history files still here, so an unreadable list hides nobody's sessions.
    private func recover() -> [Profile] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let prefix = "history-"
        let suffix = ".json"
        var ids: [String] = []
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(suffix) {
            let id = String(name.dropFirst(prefix.count).dropLast(suffix.count))
            if id.range(of: "^[a-z0-9]{1,32}$", options: .regularExpression) != nil { ids.append(id) }
        }
        ids.sort()
        if let index = ids.firstIndex(of: Profiles.defaultId) { ids.insert(ids.remove(at: index), at: 0) }
        if ids.isEmpty { ids = [Profiles.defaultId] }
        return ids.prefix(Profiles.maxProfiles).enumerated().map { index, id in
            Profile(
                id: id, nickname: id == Profiles.defaultId ? Profiles.defaultNickname : "Player \(index + 1)",
                picture: Profiles.defaultPicture, mode: .adult, dailyGoalMinutes: Profiles.adultGoalMinutes)
        }
    }

    private func prepare() throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try protect(directory)
        } catch {
            throw HistoryFileError.unprotected(reason: error.localizedDescription)
        }
    }
}
