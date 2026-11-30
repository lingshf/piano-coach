import Foundation

/// One player on this device (D11): a nickname, a preset picture and a mode. Nothing else about the
/// person is kept. Each profile has its own history file, and with it its stars, practice days and goal.
/// `hiddenLevels` are the levels (1–6, sorted) a parent hid from this profile's kid shelves (docs/ux.md).
public struct Profile: Sendable, Equatable, Hashable, Codable, Identifiable {
    public enum Mode: String, Sendable, Codable, CaseIterable {
        case kid, adult
    }

    public var id: String
    public var nickname: String
    public var picture: String
    public var mode: Mode
    public var dailyGoalMinutes: Int
    public var hiddenLevels: [Int]

    public init(
        id: String, nickname: String, picture: String, mode: Mode, dailyGoalMinutes: Int, hiddenLevels: [Int] = []
    ) {
        self.id = id
        self.nickname = nickname
        self.picture = picture
        self.mode = mode
        self.dailyGoalMinutes = dailyGoalMinutes
        self.hiddenLevels = hiddenLevels
    }

    private enum CodingKeys: String, CodingKey {
        case id, nickname, picture, mode, dailyGoalMinutes, hiddenLevels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nickname = try c.decode(String.self, forKey: .nickname)
        picture = try c.decode(String.self, forKey: .picture)
        mode = try c.decode(Mode.self, forKey: .mode)
        dailyGoalMinutes = try c.decode(Int.self, forKey: .dailyGoalMinutes)
        hiddenLevels = try c.decodeIfPresent([Int].self, forKey: .hiddenLevels) ?? []
    }

    /// Profiles without hidden levels are written as before.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(nickname, forKey: .nickname)
        try c.encode(picture, forKey: .picture)
        try c.encode(mode, forKey: .mode)
        try c.encode(dailyGoalMinutes, forKey: .dailyGoalMinutes)
        if !hiddenLevels.isEmpty { try c.encode(hiddenLevels, forKey: .hiddenLevels) }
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
    /// Profiles change only in the parent area, after the parent gate.
    case parentGateClosed
    /// `profiles.json` is not a profiles file of this version.
    case unreadable
    /// The profile was deleted but its history file is still on disk (it never comes back as a profile).
    case historyNotRemoved(reason: String)
    /// Hidden levels are 1–6.
    case invalidLevel
}

/// Profile rules (D11): 1–6 per device, unique nicknames, pictures from `pictures`.
public enum Profiles {
    public static let maxProfiles = 6
    public static let maxNicknameLength = 20
    public static let kidGoalMinutes = 10
    public static let adultGoalMinutes = 20

    /// The profile that keeps the history from before profiles existed.
    public static let defaultId = "default"
    public static let defaultNickname = "Me"
    public static let defaultPicture = "🙂"

    /// Preset pictures (animals and faces), the same on every platform; nothing else is accepted.
    public static let pictures = ["🐱", "🐶", "🐰", "🐼", "🦊", "🐸", "🐯", "🐵", "🐧", "🐨", "🙂", "😎"]

    static let version = 1

    public static func defaultGoal(_ mode: Profile.Mode) -> Int {
        mode == .kid ? kidGoalMinutes : adultGoalMinutes
    }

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
            && (1...240).contains(p.dailyGoalMinutes) && p.hiddenLevels == cleanLevels(p.hiddenLevels)
    }

    public static func isValidList(_ list: [Profile]) -> Bool {
        (1...maxProfiles).contains(list.count) && list.allSatisfy(isValid)
            && Set(list.map(\.id)).count == list.count
            && Set(list.map { $0.nickname.lowercased() }).count == list.count
    }

    public static func adding(
        to list: [Profile], id: String, nickname: String, picture: String, mode: Profile.Mode
    ) throws -> [Profile] {
        guard list.count < maxProfiles else { throw ProfileError.full }
        let profile = Profile(
            id: id, nickname: try cleanNickname(nickname), picture: picture, mode: mode,
            dailyGoalMinutes: defaultGoal(mode))
        return try checked(list + [profile], nickname: profile.nickname)
    }

    /// `list` with profile `id` renamed, given a new picture or mode; the daily goal follows a mode change.
    public static func changing(
        _ list: [Profile], id: String, nickname: String, picture: String, mode: Profile.Mode
    ) throws -> [Profile] {
        guard let old = list.first(where: { $0.id == id }) else { throw ProfileError.notFound }
        let clean = try cleanNickname(nickname)
        let goal = old.mode == mode ? old.dailyGoalMinutes : defaultGoal(mode)
        let changed = Profile(
            id: id, nickname: clean, picture: picture, mode: mode, dailyGoalMinutes: goal,
            hiddenLevels: old.hiddenLevels)
        return try checked(list.map { $0.id == id ? changed : $0 }, nickname: clean)
    }

    /// `list` with the levels profile `id` keeps off its kid shelves set to `levels` (1–6).
    public static func hidingLevels(_ list: [Profile], id: String, levels: [Int]) throws -> [Profile] {
        guard let old = list.first(where: { $0.id == id }) else { throw ProfileError.notFound }
        guard levels.allSatisfy((1...6).contains) else { throw ProfileError.invalidLevel }
        var changed = old
        changed.hiddenLevels = cleanLevels(levels)
        return try checked(list.map { $0.id == id ? changed : $0 }, nickname: old.nickname)
    }

    static func cleanLevels(_ levels: [Int]) -> [Int] {
        Array(Set(levels.filter((1...6).contains))).sorted()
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

/// The parent check before the parent area (D11): the sum of two two-digit numbers, which a child
/// cannot pass by tapping around. A right answer opens it for five minutes; a wrong one asks again.
public struct ParentGate: Sendable, Equatable {
    public static let openForMs: Int64 = 5 * 60 * 1000

    public private(set) var a: Int
    public private(set) var b: Int
    private var openedAtMs: Int64?

    /// A fixed question, for tests; the app uses `ParentGate()`.
    public init(a: Int, b: Int) {
        self.a = a
        self.b = b
    }

    public init() {
        self.init(a: Int.random(in: 10...99), b: Int.random(in: 10...99))
    }

    public var question: String { "\(a) + \(b) = ?" }

    public func isOpen(atMs now: Int64) -> Bool {
        guard let openedAtMs else { return false }
        return now >= openedAtMs && now - openedAtMs < Self.openForMs
    }

    /// Opens the gate if `answer` is the sum (digits only); otherwise asks a new question and stays closed.
    @discardableResult
    public mutating func answer(_ answer: String, atMs now: Int64) -> Bool {
        let digits = answer.trimmingCharacters(in: .whitespaces)
        if !digits.isEmpty, digits.count <= 3, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
            Int(digits) == a + b
        {
            openedAtMs = now
            return true
        }
        openedAtMs = nil
        a = Int.random(in: 10...99)
        b = Int.random(in: 10...99)
        return false
    }

    public mutating func close() {
        openedAtMs = nil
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
