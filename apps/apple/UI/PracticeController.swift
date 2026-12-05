import Foundation
import InputCore
import Observation
import Practice

/// Runs one wait-mode practice for the screen. All grading happens in `PracticeSession` (D1);
/// this type only routes input, the clock, the device-loss pause and the metronome's count-in (R14.5). With
/// Practise in chunks on, the session is a `ChunkSession` (R12) and `session` is its current step.
@MainActor
@Observable
final class PracticeController {
    /// The running plain session; `nil` while practising in chunks.
    private var plain: PracticeSession?
    /// The running chunked session (R12); `nil` without chunks.
    private(set) var chunks: ChunkSession?
    private(set) var lastResult: PracticeSession.Result?
    private(set) var setupError: String?
    /// Set when the MIDI device went away; cleared when the player resumes.
    private(set) var pausedForDeviceLoss = false
    /// Increments on every graded note so views can flash feedback even for repeated results.
    private(set) var feedbackTick = 0

    var hands: HandSelection = .both
    var section: Section?
    var goal = PracticeSession.defaultGoal
    /// Start the next session in chunks (R12).
    var chunksEnabled = false

    /// What is being played now: the plain session, or the current step of a chunked one, whose events are the
    /// step's only.
    var session: PracticeSession? { chunks?.step ?? plain }

    /// 1-based beat while the metronome counts in (R14.5), else `nil`. The cursor is ready meanwhile.
    private(set) var countInBeat: Int?
    /// Where the count-in clicks sound (the app's own audio); never part of grading.
    @ObservationIgnored var clickOutput: NoteOutput?
    /// The click output couldn't sound the count-in (`prepare()` failed): practice started at once, and the
    /// screen shows the output's reason. Cleared by the next start, restart or stop.
    private(set) var clickAudioFailed = false
    @ObservationIgnored private var countInClock: Task<Void, Never>?
    @ObservationIgnored private var clicks = MetronomeClicks()

    var isActive: Bool { session != nil }
    /// The session's report; a chunked one covers every pass of every step (R12.8).
    var report: PracticeReport? {
        let now = monotonicMilliseconds()
        return chunks?.report(atMs: now) ?? plain?.report(atMs: now)
    }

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
        clickAudioFailed = false
        plain = nil
        chunks = nil
        do {
            let events = score.events(for: hands)
            if chunksEnabled {
                chunks = try ChunkSession(events: events, section: section, goal: goal)
            } else {
                plain = try PracticeSession(events: events, section: section, goal: goal)
            }
            setupError = nil
        } catch PracticeSession.SetupError.noExpectedEvents {
            setupError = String(localized: "No notes to play for this hand and section.")
        } catch {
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
        let report = self.report
        endedChunks = chunks?.record
        stop()
        endedReport = (report?.completedEvents ?? 0) > 0 ? report : nil
        return endedReport != nil
    }

    /// The `chunks` record of the session ended early, kept with `endedReport`.
    private(set) var endedChunks: ChunkProgress.Record?

    /// The `chunks` record to save with the shown report (R12.8): the ended session's, else the running one's.
    var reportChunks: ChunkProgress.Record? {
        endedReport != nil ? endedChunks : chunks?.record
    }

    func clearEndedReport() {
        endedReport = nil
        endedChunks = nil
    }

    func stop() {
        endCountIn()
        clickAudioFailed = false
        plain = nil
        chunks = nil
        lastResult = nil
        pausedForDeviceLoss = false
    }

    /// Clears the session's progress, a chunked one back to step 1 (R12.5); with `countIn` (the metronome on)
    /// one bar of clicks plays first.
    func restart(countIn: MetronomePlan? = nil) {
        endCountIn()
        clickAudioFailed = false
        plain?.restart()
        chunks?.restart()
        lastResult = nil
        pausedForDeviceLoss = false
        if session != nil, let countIn { beginCountIn(countIn) }
    }

    /// Grades a played note; a note during the count-in ends it and is graded as usual (R14.5).
    func handle(_ message: NoteMessage) {
        guard case .on(let pitch, _) = message, session != nil else { return }
        endCountIn()
        let now = monotonicMilliseconds()
        lastResult = chunks != nil ? chunks?.play(pitch: pitch, atMs: now) : plain?.play(pitch: pitch, atMs: now)
        feedbackTick += 1
    }

    func pause() {
        endCountIn()
        plain?.pause(atMs: monotonicMilliseconds())
        chunks?.pause(atMs: monotonicMilliseconds())
    }

    func resume() {
        plain?.resume(atMs: monotonicMilliseconds())
        chunks?.resume(atMs: monotonicMilliseconds())
        pausedForDeviceLoss = false
    }

    func deviceLost() {
        guard let session, !session.isFinished else { return }
        pause()
        pausedForDeviceLoss = true
    }

    // MARK: - Count-in

    /// Clicks the plan's count-in bar at its tempo; the session is ready and grades notes meanwhile. When the
    /// click output can't sound, there is no silent count-in: practice starts at once, as with the metronome off.
    private func beginCountIn(_ plan: MetronomePlan) {
        clicks = MetronomeClicks()
        guard clickOutput?.prepare() != false else {
            clickAudioFailed = true
            return
        }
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
