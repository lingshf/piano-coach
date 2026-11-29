import Foundation

/// Arrival times for played notes and the watermark up to which tempo grading may close windows.
///
/// Every played note gets a receipt whose `token` is its place in arrival order across all sources: a
/// MIDI callback calls `receive()` before it decodes and queues its notes for the main thread (the
/// stamp and the pending registration happen under one lock); input handled where it arrives (the
/// on-screen keyboard) calls `arrive()`. `watermark()` reads the clock under the same lock and never
/// passes the oldest pending stamp, and reports the oldest pending token, so consumers can grade a
/// prefix in arrival order and never close a window while a note that arrived inside it is still on its
/// way. The MIDI handler hands each callback over with `deliver(_:enqueue:completed:)`.
public final class InputTimeline: @unchecked Sendable {
    public struct Receipt: Sendable, Equatable {
        /// Arrival order across all sources; increases with `atMs`.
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

    /// Stamps input that is handed on at once (never pending).
    public func arrive() -> Receipt {
        lock.withLock {
            nextToken += 1
            return Receipt(token: nextToken, atMs: clock())
        }
    }

    public func delivered(_ receipt: Receipt) {
        _ = lock.withLock { pending.removeValue(forKey: receipt.token) }
    }

    /// Hands over one arrival's whole batch: `enqueue` queues (or drops) all of its notes while the
    /// receipt still holds the watermark, then the receipt is released, then `completed` runs once
    /// (grade what is now ready). So nothing is graded or expired between notes of one batch.
    public func deliver(_ receipt: Receipt, enqueue: () -> Void, completed: () -> Void) {
        enqueue()
        delivered(receipt)
        completed()
    }

    /// Current time.
    public func now() -> Int64 {
        lock.withLock { clock() }
    }

    public struct Watermark: Sendable, Equatable {
        public let now: Int64
        /// Every arrival stamped before this has been delivered.
        public let watermark: Int64
        /// Token of the oldest arrival not yet delivered; notes with smaller tokens may be consumed.
        public let firstPending: Int?
    }

    /// The current time, the latest time up to which every arrival has been delivered, and the oldest
    /// arrival still on its way.
    public func watermark() -> Watermark {
        lock.withLock {
            let now = clock()
            let oldest = pending.min { $0.key < $1.key }
            return Watermark(now: now, watermark: min(now, oldest?.value ?? now), firstPending: oldest?.key)
        }
    }
}
