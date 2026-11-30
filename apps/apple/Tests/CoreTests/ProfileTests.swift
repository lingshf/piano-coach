import Foundation
import Testing

@testable import Practice

@Suite("R9 stars")
struct StarsTests {
    @Test func starsFixture() throws {
        let object = try Fixtures.json("stars/stars.json") as! [String: Any]
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count >= 18)
        for c in cases {
            let name = c["name"] as! String
            let total = c["totalEvents"] as! Int
            let completed = c["completedEvents"] as! Int
            let firstTry = c["firstTryEvents"] as! Int
            let got =
                c["mode"] as! String == "wait"
                ? Stars.wait(firstTryEvents: firstTry, completedEvents: completed, passes: c["passes"] as! Int)
                : Stars.tempo(firstTryEvents: firstTry, totalEvents: total, finished: c["finished"] as! Bool)
            #expect(got == c["stars"] as! Int, "\(name)")
        }
    }

    @Test func savedEntriesKeepTheirStarsAndTheBestIsPerScore() throws {
        var report = PracticeHistoryTests.waitReport(finished: false)
        report.firstTryEvents = 19
        report.completedEvents = 20
        let stopped = try #require(
            PracticeHistory.entry(
                id: "s", context: PracticeHistoryTests.context, goal: 3, report: report, finishedAtMs: 1))
        #expect(stopped.firstTryEvents == 19 && Stars.of(stopped) == 3)
        report.passes = []
        #expect(
            PracticeHistory.entry(
                id: "n", context: PracticeHistoryTests.context, goal: 3, report: report, finishedAtMs: 1)
                == nil)

        // Tempo stars count missed events against the player: 14 of 16 is 87.5 %, not 14 of 15.
        let tempo = try #require(
            PracticeHistory.entry(
                id: "t", context: PracticeHistoryTests.context, tempoPercent: 80,
                report: PracticeHistoryTests.tempoReport, finishedAtMs: 2))
        #expect(Stars.of(tempo) == 2)

        // Entries saved before stars have only the accuracy; 23 of 24 is recovered exactly.
        var legacy = PracticeHistoryTests.entry("old", at: 3)
        legacy.firstTryEvents = nil
        #expect(Stars.of(legacy) == 3)
        legacy.accuracy = 18.0 / 24.0
        #expect(Stars.of(legacy) == 1)

        var other = stopped
        other.id = "o"
        other.scoreId = "ode"
        other.firstTryEvents = 0
        #expect(Stars.best(in: [legacy, stopped, other], scoreId: "twinkle") == 3)
        #expect(Stars.best(in: [legacy, stopped, other], scoreId: "ode") == 0)
        #expect(Stars.best(in: [], scoreId: "twinkle") == 0)
    }

    @Test func hugeCountsJustBelowAThresholdStayBelowIt() {
        let total = (Int.max / 20) * 20
        for (twentieths, below) in [(19, 2), (16, 1), (12, 0)] {
            let exact = total / 20 * twentieths
            #expect(Stars.count(firstTry: exact - 1, of: total) == below, "\(twentieths)/20")
            #expect(Stars.count(firstTry: exact, of: total) == below + 1, "\(twentieths)/20")
        }
        #expect(Stars.count(firstTry: Int.max, of: Int.max) == 3)
    }
}

@Suite("D11 profiles")
struct ProfileTests {
    static func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "profiles-\(UUID().uuidString)")
    }

    @Test func createRenameAndDelete() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        let first = try store.load()
        #expect(first.profiles.map(\.id) == [Profiles.defaultId] && !first.migrated)

        let (list, mia) = try store.create(nickname: "  Mia ", picture: "🐰")
        #expect(list.count == 2 && mia.nickname == "Mia" && mia.dailyGoalMinutes == 20)
        #expect(throws: ProfileError.nicknameTaken("mia")) {
            try store.create(nickname: "mia", picture: "🐱")
        }
        #expect(throws: ProfileError.unknownPicture) {
            try store.create(nickname: "Leo", picture: "🍕")
        }
        #expect(throws: ProfileError.nicknameEmpty) {
            try store.create(nickname: " ", picture: "🐱")
        }

        let renamed = try store.change(id: mia.id, nickname: "Mimi", picture: "🐼")
        #expect(renamed[1].nickname == "Mimi" && renamed[1].picture == "🐼")
        #expect(try store.load().profiles == renamed)

        try Data("x".utf8).write(to: store.historyURL(for: mia.id))
        let afterDelete = try store.delete(id: mia.id)
        #expect(afterDelete == .init(profiles: [first.profiles[0]], historyKept: nil))
        #expect(!FileManager.default.fileExists(atPath: store.historyURL(for: mia.id).path))
        #expect(throws: ProfileError.lastProfile) {
            try store.delete(id: Profiles.defaultId)
        }
    }

    /// Profiles from the kid/parent version (mode, hidden levels) still load as plain users with their
    /// daily goal, and the next write leaves the old fields out.
    @Test func profilesWithTheOldKidFieldsStillLoad() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = """
            {"profiles":[{"dailyGoalMinutes":20,"id":"default","mode":"adult","nickname":"Me","picture":"🙂"},\
            {"dailyGoalMinutes":10,"hiddenLevels":[2],"id":"mia1","mode":"kid","nickname":"Mia","picture":"🐰"}],\
            "version":1}
            """
        try Data(old.utf8).write(to: store.profilesURL)
        try Data("[]".utf8).write(to: store.historyURL(for: "mia1"))
        let state = try store.load()
        #expect(state.setAsideAs == nil)
        #expect(
            state.profiles == [
                Profile(id: "default", nickname: "Me", picture: "🙂"),
                Profile(id: "mia1", nickname: "Mia", picture: "🐰", dailyGoalMinutes: 10),
            ])
        _ = try store.change(id: "mia1", nickname: "Mia", picture: "🐼")
        let written = String(decoding: try Data(contentsOf: store.profilesURL), as: UTF8.self)
        #expect(try store.load().profiles[1].dailyGoalMinutes == 10)
        for field in ["mode", "hiddenLevels"] {
            #expect(!written.contains(field), "\(field)")
        }
        #expect(FileManager.default.fileExists(atPath: store.historyURL(for: "mia1").path))
    }

    @Test func atMostSixProfiles() throws {
        var list = [Profile(id: "default", nickname: "Me", picture: "🙂")]
        for i in 1..<Profiles.maxProfiles {
            list = try Profiles.adding(to: list, id: "p\(i)", nickname: "P\(i)", picture: "🐱")
        }
        #expect(throws: ProfileError.full) {
            try Profiles.adding(to: list, id: "p9", nickname: "P9", picture: "🐱")
        }
        #expect(throws: ProfileError.nicknameTooLong) {
            try Profiles.cleanNickname(String(repeating: "a", count: 21))
        }
    }

    @Test func eachProfileHasItsOwnHistory() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let leo = try store.create(nickname: "Leo", picture: "🐱").created
        let mine = HistoryFile(url: store.historyURL(for: Profiles.defaultId))
        let theirs = HistoryFile(url: store.historyURL(for: leo.id))
        try theirs.save([PracticeHistoryTests.entry("k", at: 5)])
        #expect(try mine.load().isEmpty)
        #expect(try theirs.load().map(\.id) == ["k"])
        #expect(Stars.best(in: try mine.load(), scoreId: "twinkle") == 0)
        #expect(Stars.best(in: try theirs.load(), scoreId: "twinkle") == 3)
    }

    @Test func oldHistoryMovesIntoTheDefaultProfile() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = [PracticeHistoryTests.entry("a", at: 1), PracticeHistoryTests.entry("b", at: 2)]
        try HistoryFile(url: dir.appending(path: "history.json")).save(old)
        let store = ProfileStore(directory: dir)

        let state = try store.load()
        #expect(state.migrated && state.profiles.map(\.id) == [Profiles.defaultId])
        #expect(try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).load() == old)
        #expect(!FileManager.default.fileExists(atPath: store.legacyHistoryURL.path))
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "history.json.migrated").path))
        let again = try store.load()
        #expect(!again.migrated && again.profiles == state.profiles)
    }

    @Test func aMigrationCutShortNeverReplacesANewerHistory() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = PracticeHistoryTests.entry("old", at: 1)
        try HistoryFile(url: dir.appending(path: "history.json")).save([old])
        let store = ProfileStore(directory: dir)
        // Stopped after the copy, before the list; the default history has since gained a session.
        let newer = [PracticeHistoryTests.entry("new", at: 2), old]
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save(newer)
        #expect(try store.load().migrated)
        #expect(try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).load() == newer)
        #expect(!FileManager.default.fileExists(atPath: store.legacyHistoryURL.path))
    }

    @Test func aRecoveryCutShortIsRepeatedAndHidesNobody() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let leo = try store.create(nickname: "Leo", picture: "🐱").created
        try HistoryFile(url: store.historyURL(for: leo.id)).save([PracticeHistoryTests.entry("k", at: 5)])
        // A leftover history from before profiles is not copied over the newer default history.
        let newer = [PracticeHistoryTests.entry("new", at: 2)]
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save(newer)
        try HistoryFile(url: store.legacyHistoryURL).save([PracticeHistoryTests.entry("old", at: 1)])
        try Data("{".utf8).write(to: store.profilesURL)

        // The rebuilt list cannot be written: the unreadable one stays, so the next load rebuilds again.
        let failing = ProfileStore(directory: dir, protect: FailingCalls([2]).call)
        #expect(throws: HistoryFileError.self) { try failing.load() }
        #expect(try Data(contentsOf: store.profilesURL) == Data("{".utf8))

        let state = try store.load()
        #expect(state.profiles.map(\.id) == [Profiles.defaultId, leo.id] && state.setAsideAs != nil)
        #expect(try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).load() == newer)
        #expect(try HistoryFile(url: store.historyURL(for: leo.id)).load().map(\.id) == ["k"])
    }

    @Test func aDeletedProfileNeverComesBack() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save([])
        let leo = try store.create(nickname: "Leo", picture: "🐱").created
        try HistoryFile(url: store.historyURL(for: leo.id)).save([PracticeHistoryTests.entry("k", at: 5)])

        // The list cannot be written: nothing is deleted.
        let unwritable = ProfileStore(directory: dir, protect: FailingCalls([2]).call)
        #expect(throws: HistoryFileError.self) { try unwritable.delete(id: leo.id) }
        #expect(try store.load().profiles.map(\.id) == [Profiles.defaultId, leo.id])
        #expect(try HistoryFile(url: store.historyURL(for: leo.id)).load().map(\.id) == ["k"])

        // The history file cannot be removed: the deletion still holds and says so.
        let stuck = ProfileStore(
            directory: dir, protect: { _ in }, remove: { _ in throw CocoaError(.fileWriteNoPermission) })
        let deletion = try stuck.delete(id: leo.id)
        #expect(deletion.profiles.map(\.id) == [Profiles.defaultId] && deletion.historyKept != nil)
        #expect(!FileManager.default.fileExists(atPath: store.historyURL(for: leo.id).path))

        // An unreadable list later is rebuilt without it, and the leftover file is removed.
        try Data("{".utf8).write(to: store.profilesURL)
        #expect(try store.load().profiles.map(\.id) == [Profiles.defaultId])
        #expect(!FileManager.default.fileExists(atPath: store.deletedHistoryURL(for: leo.id).path))
    }

    @Test func aListThatCannotBeReadIsNotRebuilt() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        // A directory where the list should be: it exists but cannot be read as a file.
        try FileManager.default.removeItem(at: store.profilesURL)
        try FileManager.default.createDirectory(at: store.profilesURL, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try store.load() }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(!names.contains { $0.hasPrefix("profiles.json.") })
    }

    @Test func anUnreadableListIsKeptAndRebuiltFromTheHistories() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let leo = try store.create(nickname: "Leo", picture: "🐱").created
        try HistoryFile(url: store.historyURL(for: leo.id)).save([PracticeHistoryTests.entry("k", at: 5)])
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save([])
        try Data("{".utf8).write(to: store.profilesURL)

        let state = try store.load()
        #expect(state.setAsideAs == "profiles.json.unreadable")
        #expect(state.profiles.map(\.id) == [Profiles.defaultId, leo.id])
        #expect(Profiles.isValidList(state.profiles))
    }
}

@Suite("D11 practice days")
struct PracticeDaysTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func at(_ day: Int, hour: Int = 12, ms: Int64 = 60_000) -> HistoryEntry {
        var e = PracticeHistoryTests.entry("d\(day)-\(hour)", at: 0)
        // 2026-11-23 is a Monday.
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
        e.finishedAtMs = Int64(date.timeIntervalSince1970 * 1000)
        e.durationMs = ms
        return e
    }

    @Test func weekStickersTodaysGoalAndStreak() {
        let today = Self.calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 20))!
        let entries = [
            Self.at(22), Self.at(23), Self.at(24, ms: 90_000), Self.at(26, hour: 1, ms: 120_000),
            Self.at(26, hour: 23, ms: 30_000),
        ]
        #expect(
            PracticeDays.week(entries, today: today, calendar: Self.calendar) == [
                true, true, false, true, false, false, false,
            ])
        #expect(PracticeDays.practisedMs(entries, on: today, calendar: Self.calendar) == 150_000)
        #expect(PracticeDays.streak(entries, today: today, calendar: Self.calendar) == 1)
        let tomorrow = Self.calendar.date(byAdding: .day, value: 1, to: today)!
        #expect(PracticeDays.streak(entries, today: tomorrow, calendar: Self.calendar) == 1)
        #expect(PracticeDays.streak(entries.dropLast(2), today: today, calendar: Self.calendar) == 0)
        // Sunday belongs to the week that started on Monday.
        let sunday = Self.calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 9))!
        #expect(PracticeDays.week(entries, today: sunday, calendar: Self.calendar)[3])
    }
}

/// A `protect` that fails on the given calls (1-based), e.g. the write after a load's first check.
final class FailingCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private let failing: Set<Int>

    init(_ failing: Set<Int>) { self.failing = failing }

    @Sendable func call(_ url: URL) throws {
        lock.lock()
        calls += 1
        let fail = failing.contains(calls)
        lock.unlock()
        if fail { throw CocoaError(.fileWriteNoPermission) }
    }
}
