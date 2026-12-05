import Foundation
import Testing

@testable import Practice

/// Practise in chunks in the app (R12): its setting, a session played through its steps, the report over all passes,
/// the pass limit, restart and the saved `chunks`.
@Suite("R12 chunk session")
struct ChunkSessionTests {
    /// Four measures of two single-note events each (pitches 60–67): two chunks, three steps.
    static let events: [ExpectedEvent] = (0..<8).map { (index: Int) -> ExpectedEvent in
        let beat = Double(index % 2 * 2 + 1)
        let pitch = UInt8(60 + index)
        return ExpectedEvent(quarter: Double(index), measure: index / 2 + 1, beat: beat, pitches: [pitch])
    }
    static let wrongPitch: UInt8 = 100

    /// Plays the rest of the current step's pass at 100 ms a note from `time`, optionally with a wrong note first.
    /// Returns the last result.
    @discardableResult
    static func playPass(_ session: inout ChunkSession, wrong: Bool = false, time: inout Int64)
        -> PracticeSession.Result
    {
        if wrong {
            #expect(session.play(pitch: wrongPitch, atMs: time) == .wrong)
            time += 100
        }
        var result = PracticeSession.Result.ignored
        for event in session.step.events[session.step.currentIndex...] {
            result = session.play(pitch: event.pitches[0], atMs: time)
            time += 100
        }
        return result
    }

    @Test func theSettingIsOffByDefaultAndOnlyRunsInWaitMode() throws {
        #expect(!PracticeSettings().chunks)
        var wait = PracticeSettings(hands: .right, section: Section(from: 1, to: 4))
        wait.setChunks(true)
        #expect(wait.chunking && wait.summary == "Right · Wait · Chunks · m. 1–4")
        let tempo = PracticeSettings(mode: .tempo, tempoPercent: 75, chunks: true)
        #expect(!tempo.chunking && tempo.summary == "Both · 75 %")
        let decoded = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(wait))
        #expect(decoded == wait)
        wait.setChunks(false)
        #expect(!wait.chunking && wait.summary == "Right · Wait · m. 1–4")
    }

    @Test func settingsStoredWithoutChunksDecodeWithThemOff() throws {
        let old = #"{"hands":"left","mode":"wait","tempoPercent":100,"metronome":true,"goal":2,"tempoLadder":false}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        #expect(settings == PracticeSettings(hands: .left, metronome: true, goal: 2) && !settings.chunks)
    }

    /// Each step is a section of its own; moving on reports a pass like any other and goes to the next step's first
    /// event (R12.3–4, R12.7). The report covers every pass of every step (R12.8).
    @Test func aSessionPlaysThroughItsStepsAndReportsEveryPass() throws {
        var session = try ChunkSession(events: Self.events, goal: 1)
        let needed: [Int] = session.plan.steps.map { $0.needed }
        #expect(needed == [1, 1, 1])
        #expect(PracticeProgress.chunks(session) == "Chunk 1 of 3 · m. 1–2 · Pass 1")
        #expect(session.step.events == Array(Self.events[0...3]))
        var time: Int64 = 1_000

        #expect(Self.playPass(&session, time: &time) == .passCompleted)
        #expect(PracticeProgress.chunks(session) == "Chunk 2 of 3 · m. 3–4 · Pass 1")
        #expect(session.currentIndex == 4 && session.step.currentEvent == Self.events[4])
        #expect(Self.playPass(&session, wrong: true, time: &time) == .passCompleted)
        #expect(PracticeProgress.chunks(session) == "Chunk 2 of 3 · m. 3–4 · Pass 2")
        #expect(Self.playPass(&session, time: &time) == .passCompleted)
        #expect(PracticeProgress.chunks(session) == "Chunk 3 of 3 · m. 1–4 · Pass 1")
        #expect(session.currentIndex == 0 && session.step.events == Self.events)
        #expect(!session.isFinished)
        #expect(Self.playPass(&session, time: &time) == .goalReached)
        #expect(session.isFinished && session.step.isFinished)
        #expect(session.play(pitch: 60, atMs: time) == .ignored)

        let report = session.report(atMs: time + 5_000)
        #expect(report.totalEvents == 8 && report.completedEvents == 4 + 4 + 4 + 8)
        #expect(report.firstTryEvents == 19 && report.wrongNoteCount == 1)
        #expect(report.goalReached && report.finished && report.streak == 1)
        let clean: [Bool] = report.passes.map { $0.clean }
        #expect(clean == [true, false, true, true])
        // The wrong note was on session pass 2, the section's event 4 (the first of measure 3).
        #expect(report.wrongNotes.map { [$0.pass, $0.event, $0.measure] } == [[2, 4, 3]])
        #expect(report.measureErrors == [MeasureErrors(measure: 3, errors: 1)])
        // The clock runs from the first note to the last, across the steps: 21 notes 100 ms apart.
        #expect(report.elapsedMs == 2_000)
        #expect(Stars.of(report) == Stars.count(firstTry: 19, of: 20))
        #expect(
            session.record
                == ChunkProgress.Record(
                    steps: [
                        .init(step: 1, from: 1, to: 2, passes: 1, cleanPasses: 1),
                        .init(step: 2, from: 3, to: 4, passes: 2, cleanPasses: 1),
                        .init(step: 3, from: 1, to: 4, passes: 1, cleanPasses: 1),
                    ], completed: true))
    }

    /// The 100th pass ends the session unless it reaches the goal on the last step (R12.5).
    @Test func theHundredthPassEndsTheSession() throws {
        var session = try ChunkSession(events: Self.events, section: Section(from: 1, to: 4), goal: 3)
        var time: Int64 = 0
        for _ in 1..<PracticeSession.passLimit {
            #expect(Self.playPass(&session, wrong: true, time: &time) == .passCompleted)
        }
        #expect(PracticeProgress.chunks(session) == "Chunk 1 of 3 · m. 1–2 · Pass 100")
        #expect(Self.playPass(&session, wrong: true, time: &time) == .passLimitReached)
        #expect(session.isFinished && session.step.isFinished)
        let report = session.report(atMs: time)
        #expect(report.finished && !report.goalReached && report.passes.count == 100)
        #expect(report.wrongNotes.count == 100 && report.wrongNotes.last?.pass == 100)
        #expect(
            session.record
                == ChunkProgress.Record(
                    steps: [.init(step: 1, from: 1, to: 2, passes: 100, cleanPasses: 0)], completed: false))
    }

    /// Restart returns to step 1 and clears every pass (R12.5).
    @Test func restartGoesBackToTheFirstStep() throws {
        var session = try ChunkSession(events: Self.events, goal: 1)
        var time: Int64 = 0
        Self.playPass(&session, time: &time)
        #expect(session.progress.stepIndex == 1)
        session.restart()
        #expect(PracticeProgress.chunks(session) == "Chunk 1 of 3 · m. 1–2 · Pass 1")
        #expect(session.report(atMs: time).passes.isEmpty && session.report(atMs: time).completedEvents == 0)
        let first = ChunkProgress.StepRecord(step: 1, from: 1, to: 2, passes: 0, cleanPasses: 0)
        #expect(session.record.steps == [first])
    }

    @Test func aSessionNeedsNotesAndAGoal() {
        #expect(throws: PracticeSession.SetupError.noExpectedEvents) {
            try ChunkSession(events: Self.events, section: Section(from: 9, to: 9))
        }
        #expect(throws: PracticeSession.SetupError.invalidGoal) { try ChunkSession(events: Self.events, goal: 0) }
    }

    /// Pausing stops the clock of the current step; time paused between notes is not counted.
    @Test func pauseStopsTheClock() throws {
        var session = try ChunkSession(events: Self.events, goal: 1)
        #expect(session.play(pitch: 60, atMs: 0) == .eventCompleted)
        session.pause(atMs: 100)
        #expect(session.play(pitch: 61, atMs: 200) == .ignored)
        session.resume(atMs: 10_000)
        #expect(session.play(pitch: 61, atMs: 10_100) == .eventCompleted)
        #expect(session.report(atMs: 10_100).elapsedMs == 200)
    }

    /// A saved chunked session keeps `chunks` (R12.8); entries without it decode as before.
    @Test func historyKeepsTheChunksAndOlderEntriesHaveNone() throws {
        var session = try ChunkSession(events: Self.events, goal: 1)
        var time: Int64 = 0
        Self.playPass(&session, time: &time)
        Self.playPass(&session, wrong: true, time: &time)
        let entry = try #require(
            PracticeHistory.entry(
                id: "c", context: PracticeHistoryTests.context, goal: 1, report: session.report(atMs: time),
                chunks: session.record, finishedAtMs: 9))
        #expect(entry.passes == 2 && entry.cleanPasses == 1 && entry.goalReached == false)
        #expect(entry.totalEvents == 8 && entry.completedEvents == 8 && entry.firstTryEvents == 7)
        #expect(entry.chunks?.completed == false && entry.chunks?.steps.count == 2)
        #expect(Stars.of(entry) == Stars.count(firstTry: 7, of: 8))
        let json = String(decoding: try PracticeHistory.encode([entry]), as: UTF8.self)
        #expect(json.contains(#""chunks":{"completed":false,"steps":[{"cleanPasses":1,"from":1,"passes":1"#))
        #expect(try PracticeHistory.decode(Data(json.utf8)) == [entry])

        var plain = try PracticeSession(events: Self.events, goal: 1)
        for event in Self.events {
            _ = plain.play(pitch: event.pitches[0], atMs: 0)
        }
        let old = try #require(
            PracticeHistory.entry(
                id: "w", context: PracticeHistoryTests.context, goal: 1, report: plain.report(atMs: 0),
                finishedAtMs: 7))
        let oldJSON = String(decoding: try PracticeHistory.encode([old]), as: UTF8.self)
        #expect(!oldJSON.contains("chunks"))
        let decoded = try PracticeHistory.decode(Data(oldJSON.utf8))
        #expect(decoded == [old] && decoded.first?.chunks == nil)
    }
}
