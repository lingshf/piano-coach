/// Decides which incoming MIDI messages belong to the connection the player chose (D5).
///
/// Every connect gets a new nonzero tag, passed to CoreMIDI as the source refCon. Messages carry the
/// tag of the connection they arrived on; after a disconnect, a switch to another device or a lost
/// device, messages still queued from the old connection no longer match and are dropped.
public struct ConnectionGate: Sendable, Equatable {
    public private(set) var currentTag: Int?
    private var lastTag = 0

    public init() {}

    /// Starts a new connection and returns the tag to attach to it.
    public mutating func open() -> Int {
        lastTag += 1
        currentTag = lastTag
        return lastTag
    }

    /// Ends the current connection (disconnect, switch or device lost). Takes effect immediately.
    public mutating func close() {
        currentTag = nil
    }

    public func accepts(tag: Int) -> Bool {
        tag != 0 && tag == currentTag
    }
}
