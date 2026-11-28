import Foundation

/// Decides whether messages a virtual destination received may still be recorded.
///
/// A destination callback runs on a CoreMIDI thread and is recorded later on the main thread. It takes a
/// `Stamp` on entry, before decoding, with the endpoint it was created for. The messages are kept only if
/// that endpoint is still the plugged-in one and no clear happened since the stamp: a callback from an
/// unplugged endpoint, or one that started before a clear, is dropped; callbacks that start after a clear
/// on the same endpoint are kept.
public final class RecordGate: @unchecked Sendable {
    public struct Stamp: Sendable, Equatable {
        let endpoint: Int
        let revision: Int
    }

    private let lock = NSLock()
    private var nextEndpoint = 0
    private var activeEndpoint: Int?
    private var revision = 0

    public init() {}

    /// A new endpoint is plugged in; returns its identity, to be captured by its callback.
    public func plugIn() -> Int {
        lock.withLock {
            nextEndpoint += 1
            activeEndpoint = nextEndpoint
            revision += 1
            return nextEndpoint
        }
    }

    public func unplug() {
        lock.withLock {
            activeEndpoint = nil
            revision += 1
        }
    }

    /// The recorded log was cleared: callbacks already started are dropped.
    public func clear() {
        lock.withLock { revision += 1 }
    }

    /// Taken by `endpoint`'s callback on entry.
    public func stamp(endpoint: Int) -> Stamp {
        lock.withLock { Stamp(endpoint: endpoint, revision: revision) }
    }

    public func accepts(_ stamp: Stamp) -> Bool {
        lock.withLock { stamp.endpoint == activeEndpoint && stamp.revision == revision }
    }
}
