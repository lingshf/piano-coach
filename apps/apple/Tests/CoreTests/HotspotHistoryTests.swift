import Foundation
import Testing

@testable import Practice

@Suite("R10 saved measure mistakes and History's cumulative view")
struct HotspotHistoryTests {
    private static func counts(_ pairs: [(measure: Int, count: Int)]) -> [MeasureErrors] {
        pairs.map { MeasureErrors(measure: $0.measure, errors: $0.count) }
    }

    /// R10.2: wait and tempo sessions store all of their counts in ascending measure order; a clean one stores none.
    @Test func waitAndTempoEntriesStoreEveryCountAscending() throws {
        let reported = Self.counts([(5, 1), (2, 3), (4, 0), (9, 2), (1, 1)])
        var wait = PracticeHistoryTests.waitReport()
        wait.measureErrors = reported
        var tempo = PracticeHistoryTests.tempoReport
        tempo.measureErrors = reported
        let context = PracticeHistoryTests.context
        let fromWait = try #require(
            PracticeHistory.entry(id: "w", context: context, goal: 2, report: wait, finishedAtMs: 1))
        let fromTempo = try #require(
            PracticeHistory.entry(id: "t", context: context, tempoPercent: 80, report: tempo, finishedAtMs: 2))
        let ascending = Self.counts([(1, 1), (2, 3), (5, 1), (9, 2)])
        #expect(fromWait.measureMistakes == ascending)
        #expect(fromTempo.measureMistakes == ascending)
        #expect(PracticeHistoryTests.entry("clean", at: 3).measureMistakes.isEmpty)
    }

    /// New entries save `measureMistakes: [{measure, count}]` and read back unchanged.
    @Test func newEntriesSaveMeasureAndCount() throws {
        var entry = PracticeHistoryTests.entry("new", at: 1)
        entry.measureMistakes = Self.counts([(4, 3), (6, 1)])
        let data = try PracticeHistory.encode([entry])
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains(#""measureMistakes":[{"count":3,"measure":4},{"count":1,"measure":6}]"#), "\(json)")
        #expect(try PracticeHistory.decode(data) == [entry])
    }

    /// An entry saved before mistake hotspots still reads, with no counts.
    @Test func entriesSavedWithoutCountsDecodeAsEmpty() throws {
        let old = """
            {"version":1,"entries":[{"accuracy":1,"cleanPasses":1,"completedEvents":8,"durationMs":5000,\
            "finishedAtMs":1,"goal":1,"goalReached":true,"hands":"right","id":"old","mode":"wait","passes":1,\
            "scoreId":"scale","scoreTitle":"C Major Scale","totalEvents":8,"wrongNotes":0}]}
            """
        let entries = try PracticeHistory.decode(Data(old.utf8))
        #expect(entries.map(\.id) == ["old"])
        #expect(entries[0].measureMistakes.isEmpty)
        #expect(PracticeHistory.measureMistakes(entries, scoreId: "scale") == [[]])
    }

    /// R10.3: History sums the active profile's saved sessions of the piece, with any hands, section or mode. Other
    /// pieces and other profiles' histories never count; deleting a session removes its counts.
    @Test func historySumsOnlyTheActiveProfilesSessionsOfThePiece() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hotspots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProfileStore(directory: directory)
        let anna = HistoryFile(url: store.historyURL(for: "anna"))
        let ben = HistoryFile(url: store.historyURL(for: "ben"))

        var leftTempo = try #require(
            PracticeHistory.entry(
                id: "a2", context: PracticeHistoryTests.context, tempoPercent: 60,
                report: PracticeHistoryTests.tempoReport, finishedAtMs: 2))
        leftTempo.scoreId = "scale"
        leftTempo.hands = .left
        leftTempo.measureMistakes = Self.counts([(2, 1), (3, 1)])
        try anna.save([
            session("a1", score: "scale", Self.counts([(1, 1), (2, 2)])),
            leftTempo,
            session("a3", score: "twinkle", Self.counts([(1, 5)])),
            session("a4", score: "scale", []),
        ])
        try ben.save([session("b1", score: "scale", Self.counts([(1, 9), (3, 9)]))])

        var book = HistoryBook()
        book.loaded(try anna.load())
        let piece: Set<Int> = [1, 2, 3, 4]
        let ranked = {
            Hotspots.ranked(PracticeHistory.measureMistakes(book.entries, scoreId: "scale"), pieceMeasures: piece)
        }
        #expect(ranked() == Self.counts([(2, 3), (1, 1), (3, 1)]))

        book.delete(id: "a1")
        #expect(ranked() == Self.counts([(2, 1), (3, 1)]))
        book.clearAll()
        #expect(ranked().isEmpty)
    }

    private func session(_ id: String, score: String, _ mistakes: [MeasureErrors]) -> HistoryEntry {
        var entry = PracticeHistoryTests.entry(id, score: score, at: 1)
        entry.measureMistakes = mistakes
        return entry
    }
}
