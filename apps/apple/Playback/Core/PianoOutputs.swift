/// A message to a piano's MIDI output.
public enum PianoMessage: Equatable, Sendable {
    case noteOn(UInt8, velocity: UInt8)
    case noteOff(UInt8)
    /// CC123.
    case allNotesOff

    var kind: OutputHealth.Kind {
        switch self {
        case .noteOn: .note
        case .noteOff: .noteOff
        case .allNotesOff: .allNotesOff
        }
    }
}

/// Everything sent to pianos goes through here: it keeps `health`, and it ends the demo runs on a
/// piano before letting go of it (disconnect, the piano going away, background, quitting), so no note
/// reaches it afterwards, whatever the demo's own timer does next.
@MainActor
public final class PianoOutputs {
    /// Sends one message; returns why it failed, or `nil` when it was sent.
    public typealias Transport = @MainActor (PianoMessage, DemoEndpoint) -> String?

    public private(set) var health = OutputHealth() {
        didSet {
            if health != oldValue { onHealthChange?(health) }
        }
    }
    public var onHealthChange: ((OutputHealth) -> Void)?

    private let transport: Transport
    private var runs: [WeakRun] = []

    public init(transport: @escaping Transport) {
        self.transport = transport
    }

    @discardableResult
    public func send(_ message: PianoMessage, to piano: DemoEndpoint) -> String? {
        let error = transport(message, piano)
        health.record(message.kind, to: piano, error: error)
        return error
    }

    /// A new demo run on `piano`.
    public func startRun(on piano: DemoEndpoint) -> PianoRun {
        runs.removeAll { $0.run == nil || $0.run?.isRetired == true }
        let run = PianoRun(piano: piano, outputs: self)
        runs.append(WeakRun(run: run))
        return run
    }

    /// Lets go of `piano`: every run on it is retired (its held notes released, then CC123), then a
    /// final CC123 is sent. Returns why that final release failed; the failure also stays in `health`.
    @discardableResult
    public func cleanUp(_ piano: DemoEndpoint) -> String? {
        for entry in runs {
            if let run = entry.run, run.piano.id == piano.id {
                run.retire()
            }
        }
        runs.removeAll { $0.run == nil || $0.run?.isRetired == true }
        return send(.allNotesOff, to: piano)
    }

    private struct WeakRun {
        weak var run: PianoRun?
    }
}

/// One demo run's notes to one piano. Once retired it sends nothing more.
@MainActor
public final class PianoRun {
    public let piano: DemoEndpoint
    /// The run's first send failure (a later successful send does not clear it).
    public private(set) var failure: String? {
        didSet {
            if let failure, oldValue == nil { onFailure?(failure) }
        }
    }
    public private(set) var isRetired = false
    public var onFailure: ((String) -> Void)?

    private weak var outputs: PianoOutputs?
    /// Notes sent on whose release has not been confirmed (a failed note-off or CC123 keeps them), in order.
    private var held: [UInt8] = []

    init(piano: DemoEndpoint, outputs: PianoOutputs) {
        self.piano = piano
        self.outputs = outputs
    }

    public func noteOn(_ pitch: UInt8, velocity: UInt8) {
        guard !isRetired else { return }
        if !held.contains(pitch) { held.append(pitch) }
        send(.noteOn(pitch, velocity: velocity))
    }

    public func noteOff(_ pitch: UInt8) {
        guard !isRetired else { return }
        release(pitch)
    }

    /// CC123; if it fails, each held note is released on its own instead.
    public func allNotesOff() {
        guard !isRetired else { return }
        if send(.allNotesOff) {
            held.removeAll()
        } else {
            for pitch in held { release(pitch) }
        }
    }

    /// Releases every note not yet confirmed released, sends CC123, and refuses anything after.
    func retire() {
        guard !isRetired else { return }
        for pitch in held { release(pitch) }
        if send(.allNotesOff) { held.removeAll() }
        isRetired = true
    }

    private func release(_ pitch: UInt8) {
        if send(.noteOff(pitch)) { held.removeAll { $0 == pitch } }
    }

    /// Returns whether the message was sent.
    @discardableResult
    private func send(_ message: PianoMessage) -> Bool {
        guard let outputs else { return false }
        guard let error = outputs.send(message, to: piano) else { return true }
        if failure == nil { failure = error }
        return false
    }
}
