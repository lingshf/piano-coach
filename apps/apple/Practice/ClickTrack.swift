/// Where count-in and metronome clicks sound (R14.6): the app's own audio, never a MIDI piano.
@MainActor
public protocol ClickOutput: AnyObject {
    /// Why the output can't sound, for the screen; `nil` when it works.
    var lastError: String? { get }
    /// Makes the output ready to sound. `false` means it can't, with the reason in `lastError`.
    func prepare() -> Bool
    func noteOn(pitch: UInt8, velocity: UInt8)
    func noteOff(pitch: UInt8)
}

/// Sounds a run's click schedule (`MetronomeClicks`) on a `ClickOutput` and remembers when that output
/// can't sound, so the screen can say why (R14). A failed output gets no notes at all; the run's timing
/// never depends on it.
@MainActor
public final class ClickTrack {
    public var output: (any ClickOutput)?
    /// The output couldn't sound at the last `start()`; cleared by a `start()` that works or by `reset()`.
    public private(set) var audioFailed = false
    /// The output's reason for `audioFailed`, if it gave one.
    public private(set) var failureReason: String?
    private var clicks = MetronomeClicks()

    public init(output: (any ClickOutput)? = nil) {
        self.output = output
    }

    /// Starts a run's clicks from the first, preparing the output again (a retry after a failure). Returns
    /// `false` when it can't sound: the run's clicks then stay silent. Without an output there is nothing to
    /// fail.
    @discardableResult
    public func start() -> Bool {
        releaseAll()
        clicks = MetronomeClicks()
        let ready = output?.prepare() != false
        audioFailed = !ready
        failureReason = ready ? nil : output?.lastError
        return ready
    }

    /// Sounds the clicks of `schedule` due by song time `songMs`.
    public func advance(songMs: Double, schedule: [MetronomePlan.Click]) {
        send(clicks.advance(songMs: songMs, schedule: schedule))
    }

    /// Stops the click still sounding, if any.
    public func releaseAll() {
        send(clicks.releaseAll())
    }

    /// Stops the clicks and forgets a failure (the run ended).
    public func reset() {
        releaseAll()
        audioFailed = false
        failureReason = nil
    }

    private func send(_ actions: [MetronomeClicks.Action]) {
        guard let output, !audioFailed else { return }
        for action in actions {
            switch action {
            case .on(let pitch, let velocity): output.noteOn(pitch: pitch, velocity: velocity)
            case .off(let pitch): output.noteOff(pitch: pitch)
            }
        }
    }
}

/// Wait mode's count-in (R14.5): one bar of clicks before the first pass and after a restart, while the
/// session already grades notes. There is no silent count-in: when the clicks can't sound, practice starts
/// at once, as with the metronome off.
@MainActor
public final class WaitCountIn {
    public let plan: MetronomePlan
    private let track: ClickTrack
    /// 1-based beat while counting in, else `nil`.
    public private(set) var beat: Int?

    public init(plan: MetronomePlan, track: ClickTrack) {
        self.plan = plan
        self.track = track
    }

    /// Starts counting in. `false` when the clicks can't sound (`track.audioFailed`): there is no count-in.
    public func begin() -> Bool {
        guard track.start() else { return false }
        beat = 1
        return true
    }

    /// Moves to `songMs` since `begin()`. `false` once the count-in is over: the first event's time was
    /// reached (its state is cleared then) or it was never started or already ended.
    public func advance(songMs: Double) -> Bool {
        guard beat != nil else { return false }
        guard songMs < plan.firstEventMs else {
            end()
            return false
        }
        track.advance(songMs: songMs, schedule: plan.countIn)
        beat = min(plan.countInBeats, Int(songMs / plan.beatMs) + 1)
        return true
    }

    /// Ends the count-in and stops its sounding click, if any.
    public func end() {
        beat = nil
        track.releaseAll()
    }
}
