import Foundation

/// One user on this device (D11): a nickname and a preset picture. Nothing else about the person is kept.
/// Each profile has its own history file, and with it its stars, practice days and daily goal. Fields of
/// the kid/parent version (`mode`, `hiddenLevels`) are ignored when read and no longer written.
public struct Profile: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var id: String
    public var nickname: String
    public var picture: String
    public var dailyGoalMinutes: Int

    public init(id: String, nickname: String, picture: String, dailyGoalMinutes: Int = Profiles.dailyGoalMinutes) {
        self.id = id
        self.nickname = nickname
        self.picture = picture
        self.dailyGoalMinutes = dailyGoalMinutes
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nickname = try c.decode(String.self, forKey: .nickname)
        picture = try c.decode(String.self, forKey: .picture)
        dailyGoalMinutes = try c.decodeIfPresent(Int.self, forKey: .dailyGoalMinutes) ?? Profiles.dailyGoalMinutes
    }
}

public enum ProfileError: Error, Equatable, Sendable {
    case nicknameEmpty
    case nicknameTooLong
    case nicknameTaken(String)
    case unknownPicture
    case full
    case notFound
    case lastProfile
    /// `profiles.json` is not a profiles file of this version.
    case unreadable
    /// The profile was deleted but its history file is still on disk (it never comes back as a profile).
    case historyNotRemoved(reason: String)
}

/// Profile rules: 1–6 per device, unique nicknames, pictures from `pictures`.
public enum Profiles {
    public static let maxProfiles = 6
    public static let maxNicknameLength = 20
    /// Every new profile's daily goal (D11).
    public static let dailyGoalMinutes = 20

    /// The profile that keeps the history from before profiles existed.
    public static let defaultId = "default"
    public static let defaultNickname = "Me"
    public static let defaultPicture = "🙂"

    /// Preset pictures (animals and faces), the same on every platform; nothing else is accepted.
    public static let pictures = ["🐱", "🐶", "🐰", "🐼", "🦊", "🐸", "🐯", "🐵", "🐧", "🐨", "🙂", "😎"]

    static let version = 1

    /// The nickname as kept: trimmed, 1–20 characters, no control characters.
    public static func cleanNickname(_ name: String) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ProfileError.nicknameEmpty }
        guard clean.count <= maxNicknameLength,
            !clean.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw ProfileError.nicknameTooLong }
        return clean
    }

    public static func isValid(_ p: Profile) -> Bool {
        p.id.range(of: "^[a-z0-9]{1,32}$", options: .regularExpression) != nil
            && (try? cleanNickname(p.nickname)) == p.nickname && pictures.contains(p.picture)
            && (1...240).contains(p.dailyGoalMinutes)
    }

    public static func isValidList(_ list: [Profile]) -> Bool {
        (1...maxProfiles).contains(list.count) && list.allSatisfy(isValid)
            && Set(list.map(\.id)).count == list.count
            && Set(list.map { $0.nickname.lowercased() }).count == list.count
    }

    public static func adding(to list: [Profile], id: String, nickname: String, picture: String) throws -> [Profile] {
        guard list.count < maxProfiles else { throw ProfileError.full }
        let profile = Profile(id: id, nickname: try cleanNickname(nickname), picture: picture)
        return try checked(list + [profile], nickname: profile.nickname)
    }

    /// `list` with profile `id` renamed or given a new picture; its daily goal stays.
    public static func changing(_ list: [Profile], id: String, nickname: String, picture: String) throws -> [Profile] {
        guard let old = list.first(where: { $0.id == id }) else { throw ProfileError.notFound }
        let clean = try cleanNickname(nickname)
        let changed = Profile(id: id, nickname: clean, picture: picture, dailyGoalMinutes: old.dailyGoalMinutes)
        return try checked(list.map { $0.id == id ? changed : $0 }, nickname: clean)
    }

    /// `list` without profile `id`; the last profile cannot be deleted.
    public static func removing(_ list: [Profile], id: String) throws -> [Profile] {
        guard list.contains(where: { $0.id == id }) else { throw ProfileError.notFound }
        guard list.count > 1 else { throw ProfileError.lastProfile }
        return list.filter { $0.id != id }
    }

    private static func checked(_ list: [Profile], nickname: String) throws -> [Profile] {
        guard list.allSatisfy({ pictures.contains($0.picture) }) else { throw ProfileError.unknownPicture }
        guard isValidList(list) else { throw ProfileError.nicknameTaken(nickname) }
        return list
    }

    public static func encode(_ list: [Profile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(File(version: version, profiles: list))
    }

    public static func decode(_ data: Data) throws -> [Profile] {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == version,
            isValidList(file.profiles)
        else { throw ProfileError.unreadable }
        return file.profiles
    }

    private struct File: Codable {
        var version: Int
        var profiles: [Profile]
    }
}

/// Days practised, for the week's stickers, today's goal and the streak (D11), in local calendar days.
public enum PracticeDays {
    /// Practice time finished on `day`'s calendar day.
    public static func practisedMs(_ entries: [HistoryEntry], on day: Date, calendar: Calendar) -> Int64 {
        entries.filter { calendar.isDate(date($0), inSameDayAs: day) }.reduce(0) { $0 + max(0, $1.durationMs) }
    }

    /// Monday to Sunday of `today`'s week: whether there was practice that day.
    public static func week(_ entries: [HistoryEntry], today: Date, calendar: Calendar) -> [Bool] {
        let start = calendar.startOfDay(for: today)
        let weekday = calendar.component(.weekday, from: start)  // 1 = Sunday
        guard let monday = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: start) else {
            return Array(repeating: false, count: 7)
        }
        let days = Set(entries.map { calendar.startOfDay(for: date($0)) })
        return (0..<7).map { offset in
            calendar.date(byAdding: .day, value: offset, to: monday).map(days.contains) ?? false
        }
    }

    /// Days in a row with practice up to today; a streak that ended yesterday still counts today.
    public static func streak(_ entries: [HistoryEntry], today: Date, calendar: Calendar) -> Int {
        let days = Set(entries.map { calendar.startOfDay(for: date($0)) })
        var day = calendar.startOfDay(for: today)
        if !days.contains(day), let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        var count = 0
        while days.contains(day), let previous = calendar.date(byAdding: .day, value: -1, to: day) {
            count += 1
            day = previous
        }
        return count
    }

    private static func date(_ entry: HistoryEntry) -> Date {
        Date(timeIntervalSince1970: Double(entry.finishedAtMs) / 1000)
    }
}
