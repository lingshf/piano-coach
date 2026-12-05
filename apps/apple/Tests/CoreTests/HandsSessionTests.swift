import Foundation
import Testing

@testable import Practice

/// Hands in turn in the app (R13): its setting and its exclusion with Practise in chunks, a session played through
/// its stages, the report over all passes, the pass limit, restart and the saved `handsInTurn`.
@Suite("R13 hands session")
struct HandsSessionTests {
    /// Two measures of two events each: the right hand plays 72–75, the left 48–51 at the same quarters.
    static let right: [ExpectedEvent] = events(pitches: { [UInt8(72 + $0)] })
    static let left: [ExpectedEvent] = events(pitches: { [UInt8(48 + $0)] })
    static let both: [ExpectedEvent] = events(pitches: { [UInt8(48 + $0), UInt8(72 + $0)] })
    static let wrongPitch: UInt8 = 100

    static func events(pitches: (Int) -> [UInt8]) -> [ExpectedEvent] {
        (0..<4).map { (index: Int) -> ExpectedEvent in
            ExpectedEvent(
                quarter: Double(index), measure: index / 2 + 1, beat: Double(index % 2 + 1), pitches: pitches(index))
        }
    }

    /// Plays the rest of the current stage's pass at 100 ms a chord from `time`, optionally with a wrong note first.
    /// Returns the last result.
    @discardableResult
    static func playPass(_ session: inout HandsSession, wrong: Bool = false, time: inout Int64)
        -> PracticeSession.Result
    {
        if wrong {
            #expect(session.play(pitch: wrongPitch, atMs: time) == .wrong)
            time += 100
        }
        var result = PracticeSession.Result.ignored
        for event in session.stage.events[session.stage.currentIndex...] {
            for pitch in event.pitches {
                result = session.play(pitch: pitch, atMs: time)
            }
            time += 100
        }
        return result
    }

    @Test func theSettingIsOffByDefaultKeepsTheHandsAndOnlyRunsInWaitMode() throws {
        #expect(!PracticeSettings().handsInTurn)
        var wait = PracticeSettings(hands: .left, section: Section(from: 1, to: 2))
        wait.setHandsInTurn(true)
        #expect(wait.inTurn && wait.hands == .left && wait.summary == "In turn · Wait · m. 1–2")
        let decoded = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(wait))
        #expect(decoded == wait && decoded.handsInTurn)
        var tempo = wait
        tempo.mode = .tempo
        #expect(!tempo.inTurn && tempo.summary == "Left · 100 % · m. 1–2")
        wait.setHandsInTurn(false)
        #expect(!wait.inTurn && wait.summary == "Left · Wait · m. 1–2")
    }

    /// R12, R13: turning one on turns the other off; turning one off leaves the other as it is.
    @Test func chunksAndHandsInTurnAreNeverOnTogether() {
        var settings = PracticeSettings()
        settings.setChunks(true)
        settings.setHandsInTurn(true)
        #expect(settings.handsInTurn && !settings.chunks)
        settings.setChunks(true)
        #expect(settings.chunks && !settings.handsInTurn)
        settings.setHandsInTurn(false)
        #expect(settings.chunks)
        let both = PracticeSettings(chunks: true, handsInTurn: true)
        #expect(both.handsInTurn && !both.chunks)
    }

    @Test func settingsStoredWithoutHandsInTurnDecodeWithItOff() throws {
        let old = #"{"hands":"right","mode":"wait","tempoPercent":100,"metronome":true,"goal":2,"chunks":true}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        #expect(settings.chunks && !settings.handsInTurn)
    }

    /// Each stage is that hand's events in the span only; moving on reports a pass like any other (R13.3, R13.6).
    /// The report covers every pass of every stage against the both-hands section (R13.7).
    @Test func aSessionPlaysThroughItsStagesAndReportsEveryPass() throws {
        var session = try HandsSession(
            both: Self.both, right: Self.right, left: Self.left, section: Section(from: 2, to: 2), goal: 1)
        #expect(session.plan.stages.count == 3)
        #expect(PracticeProgress.handsInTurn(session) == "Right hand · 1 of 3 · Pass 1")
        #expect(session.hands == .right && session.stage.events == Array(Self.right[2...3]))
        var time: Int64 = 1_000

        #expect(Self.playPass(&session, time: &time) == .passCompleted)
        #expect(PracticeProgress.handsInTurn(session) == "Left hand · 2 of 3 · Pass 1")
        #expect(session.stage.events == Array(Self.left[2...3]))
        // The right hand is not played on the left hand's stage.
        #expect(session.play(pitch: 74, atMs: time) == .wrong)
        time += 100
        #expect(Self.playPass(&session, time: &time) == .passCompleted)
        #expect(PracticeProgress.handsInTurn(session) == "Left hand · 2 of 3 · Pass 2")
        #expect(Self.playPass(&session, time: &time) == .passCompleted)
        #expect(PracticeProgress.handsInTurn(session) == "Both hands · 3 of 3 · Pass 1")
        #expect(session.stage.events == Array(Self.both[2...3]))
        #expect(!session.isFinished)
        #expect(Self.playPass(&session, time: &time) == .goalReached)
        #expect(session.isFinished)
        #expect(session.play(pitch: 50, atMs: time) == .ignored)

        let report = session.report(atMs: time + 5_000)
        #expect(report.totalEvents == 2 && report.completedEvents == 2 + 2 + 2 + 2)
        #expect(report.firstTryEvents == 7 && report.wrongNoteCount == 1)
        #expect(report.goalReached && report.finished && report.streak == 1)
        let clean: [Bool] = report.passes.map { $0.clean }
        #expect(clean == [true, false, true, true])
        // The wrong note was on session pass 2, at the left hand's first event: the section's event 0.
        let wrong: [[Int]] = report.wrongNotes.map { [$0.pass, $0.event, $0.measure] }
        #expect(wrong == [[2, 0, 2]])
        #expect(report.measureErrors == [MeasureErrors(measure: 2, errors: 1)])
        #expect(Stars.of(report) == Stars.count(firstTry: 7, of: 8))
        let stages = [
            HandsProgress.StageRecord(stage: 1, hands: .right, passes: 1, cleanPasses: 1),
            HandsProgress.StageRecord(stage: 2, hands: .left, passes: 2, cleanPasses: 1),
            HandsProgress.StageRecord(stage: 3, hands: .both, passes: 1, cleanPasses: 1),
        ]
        #expect(session.record == HandsProgress.Record(stages: stages, completed: true))
    }

    /// "Pass N" counts the current stage's passes and starts at 1 on each stage, as in chunks (R13.6).
    @Test func thePassNumberRestartsOnEachStage() throws {
        var session = try HandsSession(both: Self.both, right: Self.right, left: Self.left, goal: 2)
        var time: Int64 = 0
        Self.playPass(&session, wrong: true, time: &time)
        Self.playPass(&session, time: &time)
        #expect(PracticeProgress.handsInTurn(session) == "Right hand · 1 of 3 · Pass 3")
        Self.playPass(&session, time: &time)
        #expect(PracticeProgress.handsInTurn(session) == "Left hand · 2 of 3 · Pass 1")
        Self.playPass(&session, time: &time)
        #expect(PracticeProgress.handsInTurn(session) == "Left hand · 2 of 3 · Pass 2")
        Self.playPass(&session, time: &time)
        #expect(PracticeProgress.handsInTurn(session) == "Both hands · 3 of 3 · Pass 1")
        #expect(session.report(atMs: time).passes.count == 5)
    }

    /// When a hand is silent in the span there are no one-hand stages (R13.1).
    @Test func aSilentHandLeavesOnlyBothHands() throws {
        let rest = Array(Self.left[0...1])
        var session = try HandsSession(
            both: Self.both, right: Self.right, left: rest, section: Section(from: 2, to: 2), goal: 1)
        #expect(PracticeProgress.handsInTurn(session) == "Both hands · 1 of 1 · Pass 1")
        var time: Int64 = 0
        #expect(Self.playPass(&session, time: &time) == .goalReached)
    }

    /// The 100-pass limit counts every pass across all stages (R13.4).
    @Test func theHundredthPassEndsTheSession() throws {
        var session = try HandsSession(both: Self.both, right: Self.right, left: Self.left, goal: 3)
        var time: Int64 = 0
        for _ in 1..<PracticeSession.passLimit {
            #expect(Self.playPass(&session, wrong: true, time: &time) == .passCompleted)
        }
        #expect(PracticeProgress.handsInTurn(session) == "Right hand · 1 of 3 · Pass 100")
        #expect(Self.playPass(&session, wrong: true, time: &time) == .passLimitReached)
        #expect(session.isFinished && session.stage.isFinished)
        let report = session.report(atMs: time)
        #expect(report.finished && !report.goalReached && report.passes.count == 100 && report.totalEvents == 4)
        let stage = HandsProgress.StageRecord(stage: 1, hands: .right, passes: 100, cleanPasses: 0)
        #expect(session.record == HandsProgress.Record(stages: [stage], completed: false))
    }

    /// Restart returns to the first stage and clears every pass (R13.4).
    @Test func restartGoesBackToTheFirstStage() throws {
        var session = try HandsSession(both: Self.both, right: Self.right, left: Self.left, goal: 1)
        var time: Int64 = 0
        Self.playPass(&session, time: &time)
        #expect(session.hands == .left)
        session.restart()
        #expect(PracticeProgress.handsInTurn(session) == "Right hand · 1 of 3 · Pass 1")
        #expect(session.report(atMs: time).passes.isEmpty && session.report(atMs: time).completedEvents == 0)
        let stage = HandsProgress.StageRecord(stage: 1, hands: .right, passes: 0, cleanPasses: 0)
        #expect(session.record.stages == [stage])
    }

    @Test func aSessionNeedsNotesAndAGoal() {
        #expect(throws: PracticeSession.SetupError.noExpectedEvents) {
            try HandsSession(both: Self.both, right: Self.right, left: Self.left, section: Section(from: 9, to: 9))
        }
        #expect(throws: PracticeSession.SetupError.invalidGoal) {
            try HandsSession(both: Self.both, right: Self.right, left: Self.left, goal: 0)
        }
    }

    /// A saved hands-in-turn session keeps `handsInTurn` (R13.7); entries without it decode as before.
    @Test func historyKeepsTheStagesAndOlderEntriesHaveNone() throws {
        var session = try HandsSession(both: Self.both, right: Self.right, left: Self.left, goal: 1)
        var time: Int64 = 0
        Self.playPass(&session, time: &time)
        Self.playPass(&session, wrong: true, time: &time)
        let context = PracticeHistory.Context(scoreId: "s", scoreTitle: "S", hands: .both, section: nil)
        let entry = try #require(
            PracticeHistory.entry(
                id: "h", context: context, goal: 1, report: session.report(atMs: time),
                handsInTurn: session.record, finishedAtMs: 9))
        #expect(entry.hands == .both && entry.passes == 2 && entry.cleanPasses == 1 && entry.goalReached == false)
        #expect(entry.totalEvents == 4 && entry.completedEvents == 8 && entry.firstTryEvents == 7)
        #expect(entry.handsInTurn?.completed == false && entry.handsInTurn?.stages.count == 2 && entry.chunks == nil)
        let json = String(decoding: try PracticeHistory.encode([entry]), as: UTF8.self)
        #expect(json.contains(#""handsInTurn":{"completed":false,"stages":[{"cleanPasses":1,"hands":"right""#))
        #expect(try PracticeHistory.decode(Data(json.utf8)) == [entry])

        var plain = try PracticeSession(events: Self.both, goal: 1)
        for event in Self.both {
            for pitch in event.pitches {
                _ = plain.play(pitch: pitch, atMs: 0)
            }
        }
        let old = try #require(
            PracticeHistory.entry(id: "w", context: context, goal: 1, report: plain.report(atMs: 0), finishedAtMs: 7))
        let oldJSON = String(decoding: try PracticeHistory.encode([old]), as: UTF8.self)
        #expect(!oldJSON.contains("handsInTurn"))
        let decoded = try PracticeHistory.decode(Data(oldJSON.utf8))
        #expect(decoded == [old] && decoded.first?.handsInTurn == nil)
    }
}
