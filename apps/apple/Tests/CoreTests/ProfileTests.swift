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
}

@Suite("D11 profiles")
struct ProfileTests {
    static func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "profiles-\(UUID().uuidString)")
    }

    static func openGate() -> ParentGate {
        var gate = ParentGate(a: 23, b: 48)
        let opened = gate.answer("71", atMs: 1000)
        #expect(opened)
        return gate
    }

    @Test func createRenameAndDeleteBehindTheParentGate() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        let first = try store.load()
        #expect(first.profiles.map(\.id) == [Profiles.defaultId] && !first.migrated)
        #expect(first.profiles[0].mode == .adult && first.profiles[0].dailyGoalMinutes == 20)

        let gate = Self.openGate()
        let (list, mia) = try store.create(nickname: "  Mia ", picture: "🐰", mode: .kid, gate: gate, atMs: 2000)
        #expect(list.count == 2 && mia.nickname == "Mia" && mia.mode == .kid && mia.dailyGoalMinutes == 10)
        #expect(throws: ProfileError.nicknameTaken("mia")) {
            try store.create(nickname: "mia", picture: "🐱", mode: .kid, gate: gate, atMs: 2000)
        }
        #expect(throws: ProfileError.unknownPicture) {
            try store.create(nickname: "Leo", picture: "🍕", mode: .kid, gate: gate, atMs: 2000)
        }
        #expect(throws: ProfileError.nicknameEmpty) {
            try store.create(nickname: " ", picture: "🐱", mode: .kid, gate: gate, atMs: 2000)
        }

        let renamed = try store.change(id: mia.id, nickname: "Mimi", picture: "🐼", mode: .adult, gate: gate, atMs: 3000)
        #expect(renamed[1].nickname == "Mimi" && renamed[1].picture == "🐼" && renamed[1].dailyGoalMinutes == 20)
        #expect(try store.load().profiles == renamed)

        try Data("x".utf8).write(to: store.historyURL(for: mia.id))
        let afterDelete = try store.delete(id: mia.id, gate: gate, atMs: 4000)
        #expect(afterDelete.map(\.id) == [Profiles.defaultId])
        #expect(!FileManager.default.fileExists(atPath: store.historyURL(for: mia.id).path))
        #expect(throws: ProfileError.lastProfile) {
            try store.delete(id: Profiles.defaultId, gate: gate, atMs: 4000)
        }
    }

    @Test func atMostSixProfiles() throws {
        var list = [Profile(id: "default", nickname: "Me", picture: "🙂", mode: .adult, dailyGoalMinutes: 20)]
        for i in 1..<Profiles.maxProfiles {
            list = try Profiles.adding(to: list, id: "p\(i)", nickname: "P\(i)", picture: "🐱", mode: .kid)
        }
        #expect(throws: ProfileError.full) {
            try Profiles.adding(to: list, id: "p9", nickname: "P9", picture: "🐱", mode: .kid)
        }
        #expect(throws: ProfileError.nicknameTooLong) {
            try Profiles.cleanNickname(String(repeating: "a", count: 21))
        }
    }

    @Test func theParentGateBlocksAChildsChanges() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        // Tapping around: nothing, guesses, letters and other digits never open it. A wrong answer asks
        // a new random question, so each guess gets the same one (else a later guess may be right).
        for guess in ["", "7", "70", "72", "abc", "٧١", "71.0", "+71"] {
            var fresh = ParentGate(a: 23, b: 48)
            let opened = fresh.answer(guess, atMs: 0)
            #expect(!opened, "\(guess)")
        }
        var gate = ParentGate(a: 23, b: 48)
        _ = gate.answer("70", atMs: 0)
        #expect(throws: ProfileError.parentGateClosed) {
            try store.create(nickname: "Kid", picture: "🐱", mode: .kid, gate: gate, atMs: 0)
        }
        let open = Self.openGate()
        _ = try store.create(nickname: "Kid", picture: "🐱", mode: .kid, gate: open, atMs: 1000)
        // It closes again after five minutes, or when the parent area is left.
        #expect(throws: ProfileError.parentGateClosed) {
            try store.delete(id: Profiles.defaultId, gate: open, atMs: 1000 + ParentGate.openForMs)
        }
        var closed = open
        closed.close()
        #expect(throws: ProfileError.parentGateClosed) {
            try store.change(id: Profiles.defaultId, nickname: "X", picture: "🐱", mode: .kid, gate: closed, atMs: 1000)
        }
        #expect(try store.load().profiles.count == 2)
    }

    @Test func eachProfileHasItsOwnHistory() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let kid = try store.create(nickname: "Kid", picture: "🐱", mode: .kid, gate: Self.openGate(), atMs: 1000).created
        let mine = HistoryFile(url: store.historyURL(for: Profiles.defaultId))
        let theirs = HistoryFile(url: store.historyURL(for: kid.id))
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

    @Test func aMigrationCutShortIsRepeated() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = [PracticeHistoryTests.entry("a", at: 1)]
        try HistoryFile(url: dir.appending(path: "history.json")).save(old)
        let store = ProfileStore(directory: dir)
        // Stopped after the copy, before the list: an older copy is replaced by the old history again.
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save([])
        #expect(try store.load().migrated)
        #expect(try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).load() == old)
    }

    @Test func anUnreadableListIsKeptAndRebuiltFromTheHistories() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let kid = try store.create(nickname: "Kid", picture: "🐱", mode: .kid, gate: Self.openGate(), atMs: 1000).created
        try HistoryFile(url: store.historyURL(for: kid.id)).save([PracticeHistoryTests.entry("k", at: 5)])
        try HistoryFile(url: store.historyURL(for: Profiles.defaultId)).save([])
        try Data("{".utf8).write(to: store.profilesURL)

        let state = try store.load()
        #expect(state.setAsideAs == "profiles.json.unreadable")
        #expect(state.profiles.map(\.id) == [Profiles.defaultId, kid.id])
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
