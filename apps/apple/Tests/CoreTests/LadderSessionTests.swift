import Foundation
import Testing

@testable import Practice

/// The tempo ladder in the app (R11): its setting, passes, progress text, saved record and start step.
@Suite("R11 tempo ladder session")
struct LadderSessionTests {
    static func pass(
        firstTry: Int = 4, wrong: Int = 0, missed: Int = 0, early: Int = 0, offset: Double = 10,
        errors: [MeasureErrors] = []
    ) -> TempoReport {
        TempoReport(
            totalEvents: 4, completedEvents: 4 - missed, firstTryEvents: firstTry, wrongNoteCount: wrong,
            elapsedMs: 5_000, finished: true, grades: [],
            timing: TimingStats(
                onTime: 4 - missed - early, early: early, late: 0, missed: missed, meanOffsetMs: offset,
                meanAbsOffsetMs: abs(offset)),
            wrongNotes: [], measureErrors: errors)
    }

    @Test func theSettingIsOffByDefaultAndOnlyRunsInTempoMode() throws {
        #expect(!PracticeSettings().tempoLadder)
        let wait = PracticeSettings(tempoLadder: true)
        #expect(!wait.laddering && wait.summary == "Both · Wait")
        let tempo = PracticeSettings(
            hands: .right, section: Section(from: 4, to: 4), mode: .tempo, tempoPercent: 75, tempoLadder: true)
        #expect(tempo.laddering && tempo.summary == "Right · 75 % · Ladder · m. 4")
        let decoded = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(tempo))
        #expect(decoded == tempo)
    }

    @Test func settingsStoredWithoutTheLadderDecodeWithItOff() throws {
        let old = #"{"hands":"right","mode":"tempo","tempoPercent":75,"metronome":false,"goal":2}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        #expect(
            settings == PracticeSettings(hands: .right, mode: .tempo, tempoPercent: 75, metronome: false, goal: 2))
    }

    /// Early and late do not spoil a pass; a wrong note or a missed event does (R11.2).
    @Test func aCleanPassHasNoWrongNoteAndNoMissedEvent() {
        #expect(LadderSession.isClean(Self.pass(early: 2)))
        #expect(!LadderSession.isClean(Self.pass(firstTry: 3, wrong: 1)))
        #expect(!LadderSession.isClean(Self.pass(firstTry: 3, missed: 1)))
    }

    /// Two clean passes go up a step; the progress text shows the pass being played and the new step.
    @Test func passesMoveTheLadderAndTheProgressShowsTheStep() {
        var session = LadderSession(target: 75, startStep: 3)
        #expect(session.percent == 60 && session.report == nil && session.record == nil)
        #expect(PracticeProgress.ladder(session, measure: 2) == "Pass 1 · 60 % · step 3 of 5 · m. 2")
        #expect(session.finish(Self.pass()) == .stay)
        #expect(session.finish(Self.pass(early: 1)) == .up)
        #expect(session.percent == 68)
        #expect(PracticeProgress.ladder(session, measure: nil) == "Pass 3 · 68 % · step 4 of 5")
        #expect(
            session.record
                == TempoLadder.Record(
                    target: 75, steps: [.init(step: 3, percent: 60, passes: 2, cleanPasses: 2)], reached: 60,
                    complete: false, endStep: 4))
        #expect(session.record?.summary == "Reached 60 % of 75 %")
    }

    @Test func aCompletedLadderShowsItsLastPass() {
        var session = LadderSession(target: 50, startStep: 5)
        session.finish(Self.pass())
        session.finish(Self.pass())
        #expect(session.finished && session.record?.complete == true && session.record?.reached == 50)
        #expect(session.progress == "Pass 2 · 50 % · step 5 of 5")
    }

    /// The report sums the finished passes: stars over the sums of first-try and total events (R9), hotspots over
    /// the summed measure errors (R10), the mean offsets weighted by the notes played.
    @Test func theReportSumsTheFinishedPasses() throws {
        var session = LadderSession(target: 100)
        session.finish(Self.pass(firstTry: 3, wrong: 2, offset: 20, errors: [.init(measure: 2, errors: 2)]))
        session.finish(Self.pass(firstTry: 2, missed: 2, offset: -10, errors: [.init(measure: 1, errors: 0)]))
        session.finish(Self.pass(offset: 0, errors: [.init(measure: 2, errors: 1)]))
        let report = try #require(session.report)
        #expect(report.totalEvents == 12 && report.completedEvents == 10 && report.firstTryEvents == 9)
        #expect(report.wrongNoteCount == 2 && report.finished && report.elapsedMs == 15_000)
        #expect(report.timing.missed == 2 && report.timing.onTime == 10)
        // 4 × 20 + 2 × -10 + 4 × 0 over 10 notes played.
        #expect(abs(report.timing.meanOffsetMs - 6) < 1e-9)
        #expect(report.measureErrors == [.init(measure: 1, errors: 0), .init(measure: 2, errors: 3)])
        #expect(Stars.of(report) == Stars.count(firstTry: 9, of: 12))
        #expect(TempoReport.combining([Self.pass()]) == Self.pass())
        #expect(TempoReport.combining([]) == nil)
    }

    /// A ladder below 50 % runs at its own percent: R6.1's clamp does not apply to its steps (R11.1).
    @Test func aLadderStepMayBeSlowerThanHalfTempo() throws {
        let events = [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60])]
        let step = try TempoSession(events: events, markedBpm: 100, tempoPercent: 30, clampsTempo: false)
        #expect(step.tempoPercent == 30 && step.bpm == 30)
        var again = step
        again.restart()
        #expect(again.tempoPercent == 30)
        #expect(try TempoSession(events: events, markedBpm: 100, tempoPercent: 30).tempoPercent == 50)
        #expect(throws: TempoSession.SetupError.invalidTempo) {
            try TempoSession(events: events, tempoPercent: 0, clampsTempo: false)
        }
    }

    @Test func historyKeepsTheLadderAndOlderEntriesHaveNone() throws {
        var session = LadderSession(target: 75)
        session.finish(Self.pass())
        session.finish(Self.pass())
        session.finish(Self.pass(firstTry: 3, wrong: 1))
        let entry = try #require(
            PracticeHistory.entry(
                id: "l", context: PracticeHistoryTests.context, tempoPercent: 75, report: session.report!,
                ladder: session.record, finishedAtMs: 9))
        #expect(entry.mode == .tempo && entry.tempoPercent == 75 && entry.totalEvents == 12)
        #expect(entry.ladder?.endStep == 2 && entry.ladder?.reached == 45)
        #expect(Stars.of(entry) == Stars.count(firstTry: 11, of: 12))
        let json = String(decoding: try PracticeHistory.encode([entry]), as: UTF8.self)
        #expect(json.contains(#""ladder":{"complete":false,"endStep":2,"reached":45"#))
        #expect(try PracticeHistory.decode(Data(json.utf8)) == [entry])

        let plain = PracticeHistory.entry(
            id: "t", context: PracticeHistoryTests.context, tempoPercent: 80,
            report: PracticeHistoryTests.tempoReport, finishedAtMs: 7)!
        let plainJSON = String(decoding: try PracticeHistory.encode([plain]), as: UTF8.self)
        #expect(!plainJSON.contains("ladder"))
        let decoded = try PracticeHistory.decode(Data(plainJSON.utf8))
        #expect(decoded == [plain] && decoded.first?.ladder == nil)
    }

    /// The next ladder session starts on the latest saved ladder's end step of the same piece, else step 1 (R11.5).
    @Test func theNextSessionStartsOnTheLatestEndStep() {
        func ladder(_ id: String, score: String = "twinkle", at ms: Int64, endStep: Int) -> HistoryEntry {
            var entry = PracticeHistoryTests.entry(id, score: score, at: ms)
            entry.mode = .tempo
            entry.ladder = TempoLadder.Record(target: 80, steps: [], reached: nil, complete: false, endStep: endStep)
            return entry
        }
        #expect(PracticeHistory.ladderStartStep(in: [], scoreId: "twinkle") == 1)
        let entries = [
            ladder("a", at: 1, endStep: 2), ladder("b", at: 3, endStep: 4),
            ladder("c", score: "scale", at: 5, endStep: 5), PracticeHistoryTests.entry("d", at: 6),
        ]
        #expect(PracticeHistory.ladderStartStep(in: entries, scoreId: "twinkle") == 4)
        #expect(PracticeHistory.ladderStartStep(in: entries, scoreId: "scale") == 5)
        #expect(PracticeHistory.ladderStartStep(in: entries, scoreId: "other") == 1)
    }
}
