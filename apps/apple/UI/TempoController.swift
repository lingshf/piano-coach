import Foundation
import InputCore
import Observation
import Practice

/// Runs one tempo-mode practice (R6) for the screen: the clock that moves the song on, the count-in
/// and metronome clicks, and live grade feedback. All grading happens in `TempoSession`.
@MainActor
@Observable
final class TempoController {
    /// Practice in tempo instead of wait mode.
    var enabled = false
    var tempoPercent = 100
    /// Click on every beat while playing, not only during the count-in.
    var metronome = true

    private(set) var session: TempoSession?
    private(set) var lastResult: TempoSession.Result?
    private(set) var setupError: String?
    private(set) var pausedForDeviceLoss = false
    /// Song time of the last clock tick, for the beat display.
    private(set) var songMs = 0.0
    /// Report frozen when the player ends early.
    private(set) var endedReport: TempoReport?

    /// Where the clicks sound (the speaker); never part of grading.
    @ObservationIgnored var clickOutput: NoteOutput?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var nextClick = 0

    static let accentPitch: UInt8 = 96
    static let clickPitch: UInt8 = 89

    var isActive: Bool { session != nil }

    var currentEvent: ExpectedEvent? {
        guard let session, let index = session.nextEventIndex else { return nil }
        return session.events[index]
    }

    var currentNoteIDs: Set<String> { Set(currentEvent?.noteIDs ?? []) }
    var expectedPitches: Set<UInt8> { Set(currentEvent?.pitches ?? []) }

    /// 1-based count-in beat while counting in, else `nil`.
    var countInBeat: Int? {
        guard let session, session.isStarted, session.countInBeats > 0 else { return nil }
        let beat = Int(songMs / session.beatMs)
        return beat < session.countInBeats ? beat + 1 : nil
    }

    var liveReport: TempoReport? {
        guard var session else { return nil }
        return session.report(atMs: monotonicMilliseconds())
    }

    /// The score's first marked tempo, or the R6 default.
    static func markedBpm(_ score: LoadedScore) -> Double {
        score.timemap.lazy.compactMap(\.tempo).first { $0 > 0 } ?? TempoSession.defaultMarkedBpm
    }

    /// The due times the session would use, for the fake piano's in-time script.
    static func plan(score: LoadedScore, hands: HandSelection, section: Section?, tempoPercent: Int) -> TempoSession? {
        try? TempoSession(
            events: score.events(for: hands), section: section, markedBpm: markedBpm(score), tempoPercent: tempoPercent)
    }

    func start(score: LoadedScore, hands: HandSelection, section: Section?) {
        stopClock()
        do {
            session = try TempoSession(
                events: score.events(for: hands), section: section, markedBpm: Self.markedBpm(score),
                tempoPercent: tempoPercent)
            setupError = nil
        } catch {
            session = nil
            setupError = String(localized: "No notes to play for this hand and section.")
            return
        }
        lastResult = nil
        pausedForDeviceLoss = false
        endedReport = nil
        begin()
    }

    func restart() {
        guard session != nil else { return }
        stopClock()
        session?.restart()
        lastResult = nil
        pausedForDeviceLoss = false
        begin()
    }

    func handle(_ message: NoteMessage) {
        guard case .on(let pitch, _) = message, session != nil else { return }
        let result = session?.play(pitch: pitch, atMs: monotonicMilliseconds())
        if result != .ignored { lastResult = result }
        if session?.isFinished == true { stopClock() }
    }

    func pause() {
        guard let session, session.isStarted, !session.isPaused, !session.isFinished else { return }
        self.session?.pause(atMs: monotonicMilliseconds())
        stopClock()
    }

    func resume() {
        guard session?.isPaused == true else { return }
        session?.resume(atMs: monotonicMilliseconds())
        pausedForDeviceLoss = false
        runClock()
    }

    func deviceLost() {
        guard let session, !session.isFinished, !session.isPaused else { return }
        pause()
        pausedForDeviceLoss = true
    }

    /// Ends the session. Returns `true` when there is a report worth showing.
    @discardableResult
    func end() -> Bool {
        let report = liveReport
        stop()
        endedReport = (report?.grades.isEmpty ?? true) ? nil : report
        return endedReport != nil
    }

    func clearEndedReport() {
        endedReport = nil
    }

    func stop() {
        stopClock()
        session = nil
        lastResult = nil
        pausedForDeviceLoss = false
        songMs = 0
    }

    // MARK: - Clock

    private func begin() {
        nextClick = 0
        songMs = 0
        _ = clickOutput?.prepare()
        session?.start(atMs: monotonicMilliseconds())
        runClock()
    }

    private func runClock() {
        stopClock()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.tick() else { return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
        clickOutput?.noteOff(pitch: Self.accentPitch)
        clickOutput?.noteOff(pitch: Self.clickPitch)
    }

    /// Moves the song on: misses expired events and sounds due clicks. `false` when finished.
    private func tick() -> Bool {
        guard var session, !session.isPaused else { return false }
        let now = monotonicMilliseconds()
        session.update(atMs: now)
        songMs = session.songTime(atMs: now)
        self.session = session
        if session.isFinished { return false }
        let beat = Int(songMs / session.beatMs)
        if beat >= nextClick {
            nextClick = beat + 1
            if beat < session.countInBeats || metronome {
                click(accent: beat % max(session.countInBeats, 1) == 0)
            }
        }
        return true
    }

    private func click(accent: Bool) {
        guard let output = clickOutput else { return }
        let pitch = accent ? Self.accentPitch : Self.clickPitch
        output.noteOff(pitch: pitch)
        output.noteOn(pitch: pitch, velocity: accent ? 110 : 70)
    }
}
