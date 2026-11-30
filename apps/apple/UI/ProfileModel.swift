import Foundation
import Observation
import Practice

/// The profiles on this device (D11) and the current one with its own `HistoryModel`. Switching never
/// shows another profile's history: each profile reads and writes only its own file, through one
/// `HistoryModel` kept for as long as the profile exists, so its writes stay in order across switching,
/// clean-ups and deletion. Changes go through the parent gate; file access runs off the main actor.
@MainActor
@Observable
final class ProfileModel {
    private(set) var profiles: [Profile] = []
    private(set) var current: Profile?
    private(set) var history: HistoryModel?
    private(set) var loaded = false
    /// The large-picture picker is showing (at launch with two or more profiles, or after "Switch").
    var choosing = false
    /// The parent area (profiles, devices, import, settings) is showing.
    var showParentArea = false
    /// Shown once, e.g. when the profiles list could not be read.
    var error: String?
    private(set) var gate = ParentGate()

    @ObservationIgnored let store: ProfileStore
    /// The one writer of each profile's history file.
    @ObservationIgnored private var histories: [String: HistoryModel] = [:]

    init(directory: URL = ProfileModel.defaultDirectory) {
        store = ProfileStore(directory: directory, protect: HistoryModel.excludeFromBackup)
        Task { await load() }
    }

    /// The app-private directory; UI tests start from an empty one (`-uiTestFreshData YES`).
    static var defaultDirectory: URL {
        if UserDefaults.standard.bool(forKey: "uiTestFreshData") {
            return FileManager.default.temporaryDirectory.appending(path: "uitest-\(UUID().uuidString)")
        }
        return HistoryModel.directory
    }

    private func load() async {
        let store = store
        let result = await Task.detached(priority: .userInitiated) { Result { try store.load() } }.value
        switch result {
        case .success(let state):
            profiles = state.profiles
            if let aside = state.setAsideAs {
                error = String(localized: "The profiles could not be read. They were kept as \(aside) and rebuilt.")
            }
        case .failure(let failure):
            // Practice still works with the default profile; nothing about profiles is saved.
            profiles = [
                Profile(
                    id: Profiles.defaultId, nickname: Profiles.defaultNickname, picture: Profiles.defaultPicture,
                    mode: .adult, dailyGoalMinutes: Profiles.adultGoalMinutes)
            ]
            error = String(localized: "The profiles could not be read: \(failure.localizedDescription)")
        }
        loaded = true
        if profiles.count == 1 {
            select(profiles[0].id)
        } else {
            choosing = true
        }
    }

    func select(_ id: String) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        if current?.id != id {
            current = profile
            history = history(for: id)
        }
        choosing = false
    }

    private func history(for id: String) -> HistoryModel {
        if let model = histories[id] { return model }
        let model = HistoryModel(url: store.historyURL(for: id))
        histories[id] = model
        return model
    }

    // MARK: - Parent gate

    var gateQuestion: String { gate.question }

    func isGateOpen() -> Bool { gate.isOpen(atMs: Self.nowMs()) }

    @discardableResult
    func answerGate(_ answer: String) -> Bool { gate.answer(answer, atMs: Self.nowMs()) }

    func closeGate() { gate.close() }

    // MARK: - Changes (parent area)

    func add(nickname: String, picture: String, mode: Profile.Mode) async throws {
        let (store, gate, now) = (store, gate, Self.nowMs())
        let result = try await Task.detached {
            try store.create(nickname: nickname, picture: picture, mode: mode, gate: gate, atMs: now)
        }.value
        profiles = result.profiles
    }

    /// Saves a profile's nickname, picture, mode and (with `hiddenLevels`) its hidden kid shelves together.
    /// Only the shelves changing keeps the current practice going.
    func change(
        id: String, nickname: String, picture: String, mode: Profile.Mode, hiddenLevels: [Int]? = nil
    ) async throws {
        let (store, gate, now) = (store, gate, Self.nowMs())
        profiles = try await Task.detached {
            try store.change(
                id: id, nickname: nickname, picture: picture, mode: mode, hiddenLevels: hiddenLevels, gate: gate,
                atMs: now)
        }.value
        if let updated = profiles.first(where: { $0.id == current?.id }) { current = updated }
    }

    /// Deletes a profile and its history. Deleting the current profile first switches to another one.
    /// The profile's history writer (current or not) finishes its pending writes and stops first, so the
    /// deleted file is not written again. Throws `historyNotRemoved` if the profile is gone but its file
    /// could not be removed yet.
    func delete(id: String) async throws {
        guard isGateOpen() else { throw ProfileError.parentGateClosed }
        guard profiles.count > 1 else { throw ProfileError.lastProfile }
        if current?.id == id, let other = profiles.first(where: { $0.id != id }) {
            select(other.id)
        }
        if let writer = histories.removeValue(forKey: id) {
            await writer.retire()
        }
        let (store, gate, now) = (store, gate, Self.nowMs())
        let deletion = try await Task.detached { try store.delete(id: id, gate: gate, atMs: now) }.value
        profiles = deletion.profiles
        if let reason = deletion.historyKept { throw ProfileError.historyNotRemoved(reason: reason) }
    }

    /// Clears a deleted imported score from every profile's history and waits until it is saved.
    /// Returns one message per profile whose history could not be cleared (empty when all were).
    func clearEverywhere(scoreId: String) async -> [String] {
        var failures: [String] = []
        for profile in profiles {
            if let failure = await history(for: profile.id).clearAndSave(scoreId: scoreId) {
                failures.append("\(profile.nickname): \(failure)")
            }
        }
        return failures
    }

    /// What to tell the parent when a deleted score's sessions could not be cleared everywhere.
    static func clearFailed(_ failures: [String]) -> String {
        String(
            localized:
                "The score was deleted, but its sessions could not be cleared from every history: \(failures.joined(separator: "; "))"
        )
    }

    static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }
}

extension ProfileError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .nicknameEmpty: String(localized: "Type a nickname.")
        case .nicknameTooLong: String(localized: "Use a nickname of up to 20 letters.")
        case .nicknameTaken(let name): String(localized: "There is already a profile called \(name).")
        case .unknownPicture: String(localized: "Choose one of the pictures.")
        case .full: String(localized: "This device already has 6 profiles.")
        case .notFound: String(localized: "That profile no longer exists.")
        case .lastProfile: String(localized: "The last profile cannot be deleted.")
        case .parentGateClosed: String(localized: "The parent area closed. Answer the question again.")
        case .unreadable: String(localized: "The profiles could not be read.")
        case .historyNotRemoved(let reason):
            String(
                localized:
                    "The profile was deleted, but its history file could not be removed yet (\(reason)). It is removed the next time the app starts."
            )
        }
    }
}
