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
    /// Notes sent on and not yet off, in order.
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
        held.removeAll { $0 == pitch }
        send(.noteOff(pitch))
    }

    public func allNotesOff() {
        guard !isRetired else { return }
        held.removeAll()
        send(.allNotesOff)
    }

    /// Releases the held notes, sends CC123, and refuses anything after.
    func retire() {
        guard !isRetired else { return }
        for pitch in held {
            send(.noteOff(pitch))
        }
        held.removeAll()
        send(.allNotesOff)
        isRetired = true
    }

    private func send(_ message: PianoMessage) {
        guard let outputs else { return }
        if let error = outputs.send(message, to: piano), failure == nil {
            failure = error
        }
    }
}
