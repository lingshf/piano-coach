import Foundation
import Testing

@testable import Practice

@Suite("R4.4 practice history")
struct PracticeHistoryTests {
    static let context = PracticeHistory.Context(
        scoreId: "twinkle", scoreTitle: "Twinkle", hands: .right, section: Section(from: 2, to: 3))

    static func waitReport(finished: Bool = true) -> PracticeReport {
        PracticeReport(
            totalEvents: 8, completedEvents: 24, firstTryEvents: 23, wrongNoteCount: 1, elapsedMs: 12_345, streak: 2,
            goalReached: finished, finished: finished,
            passes: [
                .init(wrongNotes: 1, clean: false), .init(wrongNotes: 0, clean: true),
                .init(wrongNotes: 0, clean: true),
            ],
            wrongNotes: [], measureErrors: [])
    }

    static func entry(_ id: String, score: String = "twinkle", at ms: Int64) -> HistoryEntry {
        var context = context
        context.scoreId = score
        return PracticeHistory.entry(id: id, context: context, goal: 2, report: waitReport(), finishedAtMs: ms)!
    }

    @Test func waitEntryKeepsTheFinishedReport() throws {
        let e = try #require(
            PracticeHistory.entry(id: "a", context: Self.context, goal: 2, report: Self.waitReport(), finishedAtMs: 5))
        #expect(e.mode == .wait && e.hands == .right && e.section == Section(from: 2, to: 3))
        #expect(e.goal == 2 && e.passes == 3 && e.cleanPasses == 2 && e.goalReached == true)
        #expect(e.completedEvents == 24 && e.wrongNotes == 1 && e.durationMs == 12_345 && e.finishedAtMs == 5)
        #expect(abs(e.accuracy - 23.0 / 24.0) < 1e-9)
        #expect(e.tempoPercent == nil && e.timing == nil)
    }

    @Test func onlySessionsWithAPassOrAFinishAreSaved() {
        var stopped = Self.waitReport(finished: false)
        let saved = PracticeHistory.entry(id: "a", context: Self.context, goal: 3, report: stopped, finishedAtMs: 1)
        #expect(saved?.passes == 3 && saved?.goalReached == false)
        stopped.passes = []
        #expect(PracticeHistory.entry(id: "a", context: Self.context, goal: 3, report: stopped, finishedAtMs: 1) == nil)
        var tempo = Self.tempoReport
        tempo.finished = false
        #expect(
            PracticeHistory.entry(id: "t", context: Self.context, tempoPercent: 80, report: tempo, finishedAtMs: 1)
                == nil)
    }

    static let tempoReport = TempoReport(
        totalEvents: 16, completedEvents: 15, firstTryEvents: 14, wrongNoteCount: 2, elapsedMs: 9_876.6, finished: true,
        grades: [],
        timing: TimingStats(onTime: 12, early: 2, late: 1, missed: 1, meanOffsetMs: -12.5, meanAbsOffsetMs: 40),
        wrongNotes: [], measureErrors: [])

    @Test func tempoEntryKeepsTimingAndTempo() throws {
        let e = try #require(
            PracticeHistory.entry(
                id: "t", context: Self.context, tempoPercent: 80, report: Self.tempoReport, finishedAtMs: 7))
        #expect(e.mode == .tempo && e.tempoPercent == 80)
        #expect(e.timing == .init(onTime: 12, early: 2, late: 1, missed: 1, meanOffsetMs: -12.5))
        #expect(e.durationMs == 9_877 && e.wrongNotes == 2 && e.completedEvents == 15 && e.totalEvents == 16)
        #expect(e.goal == nil && e.passes == nil && e.goalReached == nil)
    }

    @Test func addKeepsNewestFirstReplacesSameIdAndCaps() {
        var all: [HistoryEntry] = []
        for i in 0..<(PracticeHistory.maxEntries + 5) {
            all = PracticeHistory.adding(Self.entry("e\(i)", at: Int64(i)), to: all)
        }
        #expect(all.count == PracticeHistory.maxEntries)
        #expect(all.first?.id == "e\(PracticeHistory.maxEntries + 4)")
        #expect(all.last?.id == "e5")
        let replaced = PracticeHistory.adding(Self.entry("e5", at: 10_000), to: all)
        #expect(replaced.count == all.count && replaced.first?.id == "e5")
    }

    @Test func encodeDecodeRoundTrip() throws {
        let tempo = PracticeHistory.entry(
            id: "t", context: Self.context, tempoPercent: 80, report: Self.tempoReport, finishedAtMs: 7)!
        var whole = Self.entry("w", at: 3)
        whole.section = nil
        let entries = [tempo, whole]
        #expect(try PracticeHistory.decode(PracticeHistory.encode(entries)) == entries)
    }

    @Test(arguments: ["", "not json", "{\"version\":2,\"entries\":[]}", "{\"version\":1}", "[]"])
    func otherFilesAreUnreadable(text: String) {
        #expect(throws: HistoryFileError.unreadable) { try PracticeHistory.decode(Data(text.utf8)) }
    }
}

@Suite("R4.4 history before and after loading")
struct HistoryBookTests {
    let old = [
        PracticeHistoryTests.entry("a", at: 1), PracticeHistoryTests.entry("b", score: "scale", at: 2),
        PracticeHistoryTests.entry("c", at: 3),
    ]

    @Test func removalsBeforeLoadingAreAppliedToTheSavedHistory() {
        var book = HistoryBook()
        book.add(PracticeHistoryTests.entry("new", at: 10))
        book.delete(id: "a")
        book.clear(scoreId: "scale")
        #expect(!book.canSave)
        let needsSave = book.loaded(old)
        #expect(needsSave)
        #expect(book.entries.map(\.id) == ["new", "c"])
        #expect(book.canSave)
        // Removals only apply to the file read at start-up; a later delete is an ordinary delete.
        book.add(PracticeHistoryTests.entry("a", at: 11))
        #expect(book.entries.map(\.id) == ["a", "new", "c"])
    }

    @Test func clearAllBeforeLoadingKeepsOnlyNewSessions() {
        var book = HistoryBook()
        book.clearAll()
        book.add(PracticeHistoryTests.entry("new", at: 10))
        let needsSave = book.loaded(old)
        #expect(needsSave)
        #expect(book.entries.map(\.id) == ["new"])
    }

    @Test func unchangedLoadNeedsNoSave() {
        var book = HistoryBook()
        let needsSave = book.loaded(old)
        #expect(!needsSave)
        #expect(book.entries.map(\.id) == ["c", "b", "a"])
        book.delete(id: "b")
        book.clearAll()
        #expect(book.entries.isEmpty)
    }

    @Test func unreadableFileInPlaceIsNeverOverwritten() {
        var book = HistoryBook()
        book.add(PracticeHistoryTests.entry("new", at: 10))
        let needsSave = book.loadFailed(setAside: false)
        #expect(!needsSave)
        #expect(book.state == .readOnly && !book.canSave)
        #expect(book.entries.map(\.id) == ["new"])
    }

    @Test func setAsideFileStartsANewHistory() {
        var book = HistoryBook()
        let needsSave = book.loadFailed(setAside: true)
        #expect(!needsSave)
        var withNew = HistoryBook()
        withNew.add(PracticeHistoryTests.entry("new", at: 10))
        let newNeedsSave = withNew.loadFailed(setAside: true)
        #expect(newNeedsSave)
        #expect(book.canSave && withNew.canSave)
    }
}

private final class Protected: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    var names: [String] { lock.withLock { list } }
    func add(_ name: String) { lock.withLock { list.append(name) } }
}

@Suite("R4.4 history file")
struct HistoryFileTests {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func missingFileIsEmptyAndSavesRoundTrip() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = HistoryFile(url: dir.appending(path: "nested/history.json"))
        #expect(try file.load().isEmpty)
        let entries = [PracticeHistoryTests.entry("a", at: 1)]
        try file.save(entries)
        try file.save(entries + [PracticeHistoryTests.entry("b", at: 2)])
        #expect(try file.load().map(\.id) == ["a", "b"])
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: "nested").path) == ["history.json"])
    }

    @Test func unreadableFilesAreSetAsideUnderFreeNames() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "history.json")
        let file = HistoryFile(url: url)
        for (text, kept) in [("broken 1", "history.json.unreadable"), ("broken 2", "history.json.unreadable-1")] {
            try Data(text.utf8).write(to: url)
            #expect(throws: HistoryFileError.setAside(keptAs: kept)) { try file.load() }
            #expect(try String(contentsOf: dir.appending(path: kept), encoding: .utf8) == text)
            #expect(try file.load().isEmpty)
        }
    }

    @Test func everyReadAndWriteProtectsTheDirectoryEvenWhenRecreated() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let history = dir.appending(path: "History", directoryHint: .isDirectory)
        let protected = Protected()
        let file = HistoryFile(url: history.appending(path: "history.json")) { url in
            #expect(FileManager.default.fileExists(atPath: url.path))
            protected.add(url.lastPathComponent)
        }
        _ = try file.load()
        try FileManager.default.removeItem(at: history)
        try file.save([PracticeHistoryTests.entry("a", at: 1)])
        #expect(protected.names == ["History", "History"])
        #expect(try file.load().map(\.id) == ["a"])
    }

    @Test func failedProtectionReadsAndWritesNothing() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "history.json")
        try HistoryFile(url: url).save([PracticeHistoryTests.entry("old", at: 1)])
        let before = try Data(contentsOf: url)
        let file = HistoryFile(url: url) { _ in throw CocoaError(.fileWriteNoPermission) }
        #expect(throws: HistoryFileError.self) { try file.load() }
        #expect(throws: HistoryFileError.self) { try file.save([PracticeHistoryTests.entry("new", at: 2)]) }
        #expect(try Data(contentsOf: url) == before)
        do {
            _ = try file.save([])
        } catch HistoryFileError.unprotected {
        } catch {
            Issue.record("expected unprotected, got \(error)")
        }

        var book = HistoryBook()
        book.add(PracticeHistoryTests.entry("new", at: 2))
        book.loaded([])
        book.storageUnavailable()
        #expect(book.state == .readOnly && !book.canSave)
        #expect(book.entries.map(\.id) == ["new"])
    }

    @Test func asideNameSkipsTakenNames() {
        #expect(HistoryFile.asideName(for: "h", existing: []) == "h.unreadable")
        #expect(HistoryFile.asideName(for: "h", existing: ["h.unreadable", "h.unreadable-1"]) == "h.unreadable-2")
    }
}
