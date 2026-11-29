import Foundation

/// Plays a fake-piano script on its own task with absolute deadlines.
///
/// Notes are sent from that task, never from the main thread: a busy main thread (UI-test snapshots,
/// score rendering) must not delay them, or the app receives them late and grades them late. Only the
/// `start`/`pause`/`resume` steps, which a player does on screen, go through `control`; later steps
/// follow the moment `start` returned, like a player counting from the count-in.
public final class FakeScriptRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool { lock.withLock { cancelled } }

    /// Stops the script. Waits for a send in progress, so nothing is sent once this returns.
    public func cancel() {
        lock.withLock { cancelled = true }
    }

    /// Runs `script` until it ends or is cancelled. `send` is called for note steps, `control` for the
    /// other steps.
    public func run<C: Clock>(
        _ script: FakePianoScript,
        clock: C,
        send: @Sendable (FakePianoScript.Action) -> Void,
        control: @Sendable (FakePianoScript.Action) async -> Void
    ) async where C.Duration == Duration {
        var begin = clock.now
        for step in script.steps {
            try? await clock.sleep(until: begin.advanced(by: .milliseconds(step.atMs)), tolerance: nil)
            guard !isCancelled, !Task.isCancelled else { return }
            switch step.action {
            case .start, .pause, .resume:
                await control(step.action)
                if case .start = step.action { begin = clock.now.advanced(by: .milliseconds(-step.atMs)) }
            case .noteOn, .noteOff:
                let sent = lock.withLock {
                    guard !cancelled else { return false }
                    send(step.action)
                    return true
                }
                guard sent else { return }
            }
        }
    }
}
