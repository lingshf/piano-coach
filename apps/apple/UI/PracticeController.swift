import Foundation
import InputCore
import Observation
import Practice

/// Runs one wait-mode practice for the screen. All grading happens in `PracticeSession` (D1);
/// this type only routes input, the clock and the device-loss pause.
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

    var isActive: Bool { session != nil }
    var report: PracticeReport? { session?.report(atMs: monotonicMilliseconds()) }

    var currentNoteIDs: Set<String> { Set(session?.currentEvent?.noteIDs ?? []) }

    /// Note ids of the current event whose pitch has been played.
    var matchedNoteIDs: Set<String> {
        guard let session, let event = session.currentEvent else { return [] }
        return Set(event.noteIDs.filter { id in noteIDPitch[id].map(session.matchedPitches.contains) ?? false })
    }

    var expectedPitches: Set<UInt8> { Set(session?.currentEvent?.pitches ?? []) }

    func start(score: LoadedScore) {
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
        session = nil
        lastResult = nil
        pausedForDeviceLoss = false
    }

    func restart() {
        session?.restart()
        lastResult = nil
        pausedForDeviceLoss = false
    }

    func handle(_ message: NoteMessage) {
        guard case .on(let pitch, _) = message, session != nil else { return }
        lastResult = session?.play(pitch: pitch, atMs: monotonicMilliseconds())
        feedbackTick += 1
    }

    func pause() {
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

    /// Note id -> pitch for the loaded score, for the matched-note colouring.
    @ObservationIgnored var noteIDPitch: [String: UInt8] = [:]
}
