import Foundation
import Observation
import Practice
import PlaybackCore

/// Plays a score through a `NoteOutput` with the highlight following along. Speed scales the
/// written tempo; demo playback never counts as practice.
@MainActor
@Observable
final class DemoPlayer {
    enum State {
        case stopped, playing, paused
    }

    private(set) var state: State = .stopped
    /// Position in score milliseconds at the written tempo.
    private(set) var positionMs: Double = 0
    private(set) var highlighted: Set<String> = []
    /// 0.5 = half speed, 1 = written tempo.
    var speed: Double = 1.0 {
        didSet { rebase() }
    }

    @ObservationIgnored private var schedule: PlaybackSchedule?
    @ObservationIgnored private var cues: [Cue] = []
    @ObservationIgnored private var nextCue = 0
    @ObservationIgnored private var output: NoteOutput?
    @ObservationIgnored private var sounding: Set<UInt8> = []
    @ObservationIgnored private var anchorUptime: TimeInterval = 0
    @ObservationIgnored private var anchorPositionMs: Double = 0
    @ObservationIgnored private var ticker: Task<Void, Never>?

    private struct Cue {
        var timeMs: Double
        var isOn: Bool
        var pitch: UInt8
    }

    var durationMs: Double { schedule?.durationMs ?? 0 }

    func load(_ schedule: PlaybackSchedule) {
        stop()
        self.schedule = schedule
        // Releases sort before attacks at the same time so repeated pitches re-strike.
        cues = schedule.notes
            .flatMap { [Cue(timeMs: $0.startMs, isOn: true, pitch: $0.pitch), Cue(timeMs: $0.endMs, isOn: false, pitch: $0.pitch)] }
            .sorted { ($0.timeMs, $0.isOn ? 1 : 0) < ($1.timeMs, $1.isOn ? 1 : 0) }
    }

    func play(through output: NoteOutput) {
        guard schedule != nil, state != .playing else { return }
        if self.output !== output {
            silence()
        }
        self.output = output
        if positionMs >= durationMs {
            seek(to: 0)
        }
        state = .playing
        rebase()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    func pause() {
        guard state == .playing else { return }
        ticker?.cancel()
        ticker = nil
        silence()
        state = .paused
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        silence()
        state = .stopped
        seek(to: 0)
        highlighted = []
    }

    private func seek(to ms: Double) {
        positionMs = ms
        nextCue = cues.firstIndex { $0.timeMs >= ms } ?? cues.count
        updateHighlight()
    }

    private func rebase() {
        anchorUptime = ProcessInfo.processInfo.systemUptime
        anchorPositionMs = positionMs
    }

    private func tick() {
        guard state == .playing, let output else { return }
        let elapsed = (ProcessInfo.processInfo.systemUptime - anchorUptime) * 1000 * speed
        positionMs = anchorPositionMs + elapsed
        while nextCue < cues.count, cues[nextCue].timeMs <= positionMs {
            let cue = cues[nextCue]
            if cue.isOn {
                output.noteOn(pitch: cue.pitch, velocity: 80)
                sounding.insert(cue.pitch)
            } else {
                output.noteOff(pitch: cue.pitch)
                sounding.remove(cue.pitch)
            }
            nextCue += 1
        }
        updateHighlight()
        if positionMs >= durationMs {
            ticker?.cancel()
            ticker = nil
            silence()
            state = .stopped
            highlighted = []
        }
    }

    private func updateHighlight() {
        guard let schedule, let index = schedule.frameIndex(at: positionMs) else {
            if !highlighted.isEmpty { highlighted = [] }
            return
        }
        let ids = Set(schedule.frames[index].noteIDs)
        if ids != highlighted { highlighted = ids }
    }

    private func silence() {
        for pitch in sounding {
            output?.noteOff(pitch: pitch)
        }
        sounding.removeAll()
    }
}
