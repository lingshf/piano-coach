import Foundation
import InputCore
import Observation
import Practice

/// Runs one wait-mode practice for the screen. All grading happens in `PracticeSession` (D1);
/// this type only routes input, the clock and the device-loss pause. With Practise in chunks on, the session is a
/// `ChunkSession` (R12) and `session` is its current step.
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

    func start(score: LoadedScore) {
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
        plain = nil
        chunks = nil
        lastResult = nil
        pausedForDeviceLoss = false
    }

    /// Clears the session's progress; a chunked one goes back to step 1 (R12.5).
    func restart() {
        plain?.restart()
        chunks?.restart()
        lastResult = nil
        pausedForDeviceLoss = false
    }

    func handle(_ message: NoteMessage) {
        guard case .on(let pitch, _) = message, session != nil else { return }
        let now = monotonicMilliseconds()
        lastResult = chunks != nil ? chunks?.play(pitch: pitch, atMs: now) : plain?.play(pitch: pitch, atMs: now)
        feedbackTick += 1
    }

    func pause() {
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

    /// Note id -> pitch for the loaded score, for the matched-note colouring.
    @ObservationIgnored var noteIDPitch: [String: UInt8] = [:]
}
