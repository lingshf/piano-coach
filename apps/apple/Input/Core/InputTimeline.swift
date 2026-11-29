import Foundation

/// Arrival times for played notes and the watermark up to which tempo grading may close windows.
///
/// A MIDI callback calls `receive()` before it queues its notes for the main thread; the stamp and the
/// pending registration happen under one lock. `watermark()` reads the clock under the same lock and
/// never passes the oldest pending stamp, so a window is never closed as missed while a note that
/// arrived inside it is still waiting in the queue. The handler calls `delivered(_:)` once it has
/// graded (or dropped) the notes.
public final class InputTimeline: @unchecked Sendable {
    public struct Receipt: Sendable, Equatable {
        public let token: Int
        /// Monotonic milliseconds at arrival.
        public let atMs: Int64
    }

    private let lock = NSLock()
    private let clock: @Sendable () -> Int64
    private var pending: [Int: Int64] = [:]
    private var nextToken = 0

    public init(clock: @escaping @Sendable () -> Int64) {
        self.clock = clock
    }

    /// Stamps an arrival and holds the watermark at or below it until `delivered`.
    public func receive() -> Receipt {
        lock.withLock {
            nextToken += 1
            let receipt = Receipt(token: nextToken, atMs: clock())
            pending[receipt.token] = receipt.atMs
            return receipt
        }
    }

    public func delivered(_ receipt: Receipt) {
        _ = lock.withLock { pending.removeValue(forKey: receipt.token) }
    }

    /// Current time, for input that is handled where it arrives (the on-screen keyboard).
    public func now() -> Int64 {
        lock.withLock { clock() }
    }

    /// The current time and the latest time up to which every arrival has been delivered.
    public func watermark() -> (now: Int64, watermark: Int64) {
        lock.withLock {
            let now = clock()
            return (now, min(now, pending.values.min() ?? now))
        }
    }
}
