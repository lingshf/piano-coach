import Foundation
import Testing

@testable import Practice

/// A click output that records what it was sent and fails `prepare()` while `fails` is set.
@MainActor
private final class FakeClickOutput: ClickOutput {
    var fails: Bool
    var prepareCount = 0
    var notes: [MetronomeClicks.Action] = []

    init(fails: Bool) {
        self.fails = fails
    }

    var lastError: String? { fails ? "Sound is unavailable: test" : nil }

    func prepare() -> Bool {
        prepareCount += 1
        return !fails
    }

    func noteOn(pitch: UInt8, velocity: UInt8) { notes.append(.on(pitch: pitch, velocity: velocity)) }
    func noteOff(pitch: UInt8) { notes.append(.off(pitch: pitch)) }
}

/// R14 with a click output that can't sound (review R3): timing and grading never depend on the clicks, and the
/// failure is kept for the screen until a new run or retry.
@MainActor
@Suite("R14 click-audio failure")
struct ClickAudioFailureTests {
    private static func plan() throws -> MetronomePlan {
        let fixture = try #require(try MetronomeFixture.all().first)
        return try #require(
            MetronomePlan(
                events: fixture.events, measures: fixture.measures, tempoMap: fixture.tempoMap,
                tempoPercent: fixture.tempoPercent))
    }

    @Test func waitModeSkipsTheCountInWhenTheClicksCantSound() throws {
        let plan = try Self.plan()
        let output = FakeClickOutput(fails: true)
        let track = ClickTrack(output: output)
        let countIn = WaitCountIn(plan: plan, track: track)

        #expect(!countIn.begin())
        #expect(countIn.beat == nil)
        #expect(track.audioFailed && track.failureReason == "Sound is unavailable: test")
        // Nothing counts in, at any time: practice started at once.
        for songMs in stride(from: 0, to: plan.firstEventMs, by: plan.beatMs / 4) {
            #expect(!countIn.advance(songMs: songMs))
        }
        #expect(countIn.beat == nil)
        #expect(output.prepareCount == 1 && output.notes.isEmpty)
    }

    @Test func waitModeCountsInWhenTheClicksSound() throws {
        let plan = try Self.plan()
        let output = FakeClickOutput(fails: false)
        let track = ClickTrack(output: output)
        let countIn = WaitCountIn(plan: plan, track: track)

        #expect(countIn.begin())
        #expect(countIn.beat == 1 && !track.audioFailed)
        var beats: [Int] = []
        for songMs in stride(from: 0, to: plan.firstEventMs, by: 10) {
            #expect(countIn.advance(songMs: songMs))
            if let beat = countIn.beat, beats.last != beat { beats.append(beat) }
        }
        #expect(beats == Array(1...plan.countInBeats))
        // The first event's time ends the count-in and clears its state.
        #expect(!countIn.advance(songMs: plan.firstEventMs))
        #expect(countIn.beat == nil)
        #expect(output.notes.filter { if case .on = $0 { true } else { false } }.count == plan.countInBeats)
    }

    @Test func tempoModeKeepsTheCountInTimingAndBeatsButSendsNoClicks() throws {
        let plan = try Self.plan()
        let fixture = try #require(try MetronomeFixture.all().first)
        var session = try TempoSession(
            events: fixture.events, tempoMap: fixture.tempoMap, tempoPercent: fixture.tempoPercent,
            clampsTempo: false, countInBeats: plan.countInBeats)
        let output = FakeClickOutput(fails: true)
        let track = ClickTrack(output: output)

        #expect(!track.start())
        session.start(atMs: 0)
        let schedule = plan.schedule(metronome: true)
        var beats: [Int] = []
        let lastMs = schedule.last.map { $0.timeMs + 100 } ?? plan.firstEventMs
        for songMs in stride(from: 0, through: lastMs, by: 10) {
            track.advance(songMs: songMs, schedule: schedule)
            if let beat = session.countInBeat(atSongMs: songMs), beats.last != beat { beats.append(beat) }
        }
        // Same count-in timing and beat display as with sound: beat k from (k - 1) beats, none from the first event.
        #expect(beats == Array(1...plan.countInBeats))
        #expect(session.countInBeat(atSongMs: plan.firstEventMs - 1) == plan.countInBeats)
        #expect(session.countInBeat(atSongMs: plan.firstEventMs) == nil)
        #expect(abs(session.due[0] - plan.firstEventMs) < 1e-6)
        #expect(output.notes.isEmpty)
        track.releaseAll()
        #expect(output.notes.isEmpty && track.audioFailed)
    }

    @Test func aNewStartRetriesAndResetForgetsTheFailure() throws {
        let plan = try Self.plan()
        let output = FakeClickOutput(fails: true)
        let track = ClickTrack(output: output)

        #expect(!track.start())
        #expect(track.audioFailed)
        // Still failing: a retry fails again and keeps the reason.
        #expect(!track.start())
        #expect(track.audioFailed && track.failureReason != nil && output.prepareCount == 2)
        // The run ends: the failure is forgotten.
        track.reset()
        #expect(!track.audioFailed && track.failureReason == nil)

        // The audio works again: the next start sounds the clicks.
        #expect(!track.start())
        output.fails = false
        #expect(track.start())
        #expect(!track.audioFailed && track.failureReason == nil)
        track.advance(songMs: 0, schedule: plan.countIn)
        #expect(output.notes == [.on(pitch: MetronomeClicks.accentPitch, velocity: MetronomeClicks.accentVelocity)])
        track.reset()
        #expect(output.notes.last == .off(pitch: MetronomeClicks.accentPitch))
    }

    @Test func noOutputMeansNothingToFail() {
        let track = ClickTrack()
        #expect(track.start() && !track.audioFailed)
    }
}
