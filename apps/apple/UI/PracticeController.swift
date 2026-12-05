import Foundation
import InputCore
import Observation
import Practice

/// Runs one wait-mode practice for the screen. All grading happens in `PracticeSession` (D1);
/// this type only routes input, the clock, the device-loss pause and the metronome's count-in (R14.5).
@MainActor
@Observable
final class PracticeController {
    private(set) var session: PracticeSession?
    private(set) var lastResult: PracticeSession.Result?
    private(set) var setupError: String?
    /// Set when the MIDI device went away; cleared when the player resumes.
    private(set) var pausedForDeviceLoss = false
    /// Increments on every graded note so views can flash feedback even for repeated results.
    private(set) var feedbackTick = 0

    var hands: HandSelection = .both
    var section: Section?
    var goal = PracticeSession.defaultGoal

    /// 1-based beat while the metronome counts in (R14.5), else `nil`. The cursor is ready meanwhile.
    private(set) var countInBeat: Int?
    /// Where the count-in clicks sound (the app's own audio); never part of grading.
    @ObservationIgnored var clickOutput: NoteOutput?
    @ObservationIgnored private var countInClock: Task<Void, Never>?
    @ObservationIgnored private var clicks = MetronomeClicks()

    var isActive: Bool { session != nil }
    var report: PracticeReport? { session?.report(atMs: monotonicMilliseconds()) }

    var currentNoteIDs: Set<String> { Set(session?.currentEvent?.noteIDs ?? []) }

    /// Note ids of the current event whose pitch has been played.
    var matchedNoteIDs: Set<String> {
        guard let session, let event = session.currentEvent else { return [] }
        return Set(event.noteIDs.filter { id in noteIDPitch[id].map(session.matchedPitches.contains) ?? false })
    }

    var expectedPitches: Set<UInt8> { Set(session?.currentEvent?.pitches ?? []) }

    /// Starts a session; with `countIn` (the metronome on) one bar of clicks plays first.
    func start(score: LoadedScore, countIn: MetronomePlan? = nil) {
        endCountIn()
        do {
            session = try PracticeSession(events: score.events(for: hands), section: section, goal: goal)
            setupError = nil
        } catch PracticeSession.SetupError.noExpectedEvents {
            session = nil
            setupError = String(localized: "No notes to play for this hand and section.")
        } catch {
            session = nil
            setupError = String(localized: "Choose a goal of at least 1.")
        }
        lastResult = nil
        pausedForDeviceLoss = false
        if session != nil, let countIn { beginCountIn(countIn) }
    }

    /// Report frozen when the player ends practice early; the session is gone, so later input is
    /// not graded and the elapsed time stops.
    private(set) var endedReport: PracticeReport?

    /// Ends the session. Returns `true` when there is a report worth showing.
    @discardableResult
    func end() -> Bool {
        pause()
        let report = session?.report(atMs: monotonicMilliseconds())
        stop()
        endedReport = (report?.completedEvents ?? 0) > 0 ? report : nil
        return endedReport != nil
    }

    func clearEndedReport() {
        endedReport = nil
    }

    func stop() {
        endCountIn()
        session = nil
        lastResult = nil
        pausedForDeviceLoss = false
    }

    /// Begins the pass again; with `countIn` (the metronome on) one bar of clicks plays first.
    func restart(countIn: MetronomePlan? = nil) {
        endCountIn()
        session?.restart()
        lastResult = nil
        pausedForDeviceLoss = false
        if session != nil, let countIn { beginCountIn(countIn) }
    }

    /// Grades a played note; a note during the count-in ends it and is graded as usual (R14.5).
    func handle(_ message: NoteMessage) {
        guard case .on(let pitch, _) = message, session != nil else { return }
        endCountIn()
        lastResult = session?.play(pitch: pitch, atMs: monotonicMilliseconds())
        feedbackTick += 1
    }

    func pause() {
        endCountIn()
        session?.pause(atMs: monotonicMilliseconds())
    }

    func resume() {
        session?.resume(atMs: monotonicMilliseconds())
        pausedForDeviceLoss = false
    }

    func deviceLost() {
        guard let session, !session.isFinished else { return }
        pause()
        pausedForDeviceLoss = true
    }

    // MARK: - Count-in

    /// Clicks the plan's count-in bar at its tempo; the session is ready and grades notes meanwhile.
    private func beginCountIn(_ plan: MetronomePlan) {
        clicks = MetronomeClicks()
        _ = clickOutput?.prepare()
        let startMs = monotonicMilliseconds()
        countInBeat = 1
        countInClock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let songMs = Double(monotonicMilliseconds() - startMs)
                guard songMs < plan.firstEventMs else {
                    self.endCountIn()
                    return
                }
                self.send(self.clicks.advance(songMs: songMs, schedule: plan.countIn))
                let beat = min(plan.countInBeats, Int(songMs / plan.beatMs) + 1)
                if self.countInBeat != beat { self.countInBeat = beat }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Stops the count-in and its sounding click, if any.
    private func endCountIn() {
        countInClock?.cancel()
        countInClock = nil
        countInBeat = nil
        send(clicks.releaseAll())
    }

    private func send(_ actions: [MetronomeClicks.Action]) {
        guard let output = clickOutput else { return }
        for action in actions {
            switch action {
            case .on(let pitch, let velocity): output.noteOn(pitch: pitch, velocity: velocity)
            case .off(let pitch): output.noteOff(pitch: pitch)
            }
        }
    }

    /// Note id -> pitch for the loaded score, for the matched-note colouring.
    @ObservationIgnored var noteIDPitch: [String: UInt8] = [:]
}
