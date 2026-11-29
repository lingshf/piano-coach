/// A MIDI endpoint as the routing rule sees it.
public struct DemoEndpoint: Equatable, Sendable {
    public let id: Int32
    public let name: String
    /// The device (CoreMIDI entity) the endpoint belongs to; `nil` for virtual endpoints.
    public let device: Int32?
    public let isOffline: Bool

    public init(id: Int32, name: String, device: Int32?, isOffline: Bool = false) {
        self.id = id
        self.name = name
        self.device = device
        self.isOffline = isOffline
    }
}

/// Where the demo plays. A connected piano plays it itself, with no local sound; with no piano
/// connected it plays on this device.
public enum DemoRoute: Equatable, Sendable {
    case speaker
    /// The MIDI destination of the connected piano.
    case piano(Int32)

    /// `connected` is the input the player connected (nil when none, or when it was lost). Its
    /// output is the online destination of the same device, or else the one with the same name.
    /// A connected input without an output (e.g. a keyboard that only sends) leaves the speaker.
    public init(connected: DemoEndpoint?, destinations: [DemoEndpoint]) {
        guard let connected else {
            self = .speaker
            return
        }
        let online = destinations.filter { !$0.isOffline }
        let sameDevice = connected.device.flatMap { device in online.first { $0.device == device } }
        if let output = sameDevice ?? online.first(where: { $0.name == connected.name }) {
            self = .piano(output.id)
        } else {
            self = .speaker
        }
    }
}
