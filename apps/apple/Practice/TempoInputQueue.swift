/// Hands played notes from every source (MIDI, on-screen keyboard, fake piano) to a `TempoSession` in
/// arrival order (R6).
///
/// Notes can reach the grader out of order: a MIDI note is stamped in its callback but handled later on
/// the main thread, while a keyboard tap is handled at once. Each note carries its arrival `order` (a
/// counter that increases with its stamp, shared by all sources). Notes wait here until every earlier
/// arrival has been handed over, then are graded at their own stamps, oldest first; only after that are
/// windows closed up to the watermark. So an earlier note is never overtaken, and a chord is graded by
/// the note that arrived last.
public struct TempoInputQueue: Sendable {
    public var session: TempoSession
    private var waiting: [Note] = []
    private var nextSeq = 0

    private struct Note: Sendable {
        var order: Int
        var seq: Int
        var pitch: UInt8
        var atMs: Int64
    }

    public init(session: TempoSession) {
        self.session = session
    }

    public var waitingCount: Int { waiting.count }

    /// Queues a note-on that arrived at `atMs` as arrival number `order`.
    public mutating func enqueue(pitch: UInt8, atMs: Int64, order: Int) {
        nextSeq += 1
        waiting.append(Note(order: order, seq: nextSeq, pitch: pitch, atMs: atMs))
    }

    /// Grades, in arrival order, every queued note that arrived before `firstPending` (the oldest
    /// arrival not yet handed over; `nil` = none), then misses events whose window closed by
    /// `watermarkMs`. Returns the results of the graded notes in order.
    @discardableResult
    public mutating func advance(firstPending: Int?, watermarkMs: Int64) -> [TempoSession.Result] {
        waiting.sort { ($0.order, $0.seq) < ($1.order, $1.seq) }
        let ready = waiting.prefix { note in firstPending.map { note.order < $0 } ?? true }
        waiting.removeFirst(ready.count)
        let results = ready.map { session.play(pitch: $0.pitch, atMs: $0.atMs) }
        session.update(atMs: watermarkMs)
        return results
    }

    /// Drops queued notes (a new start or restart).
    public mutating func clear() {
        waiting.removeAll()
    }
}
