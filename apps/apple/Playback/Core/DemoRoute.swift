/// Where the demo plays. The speaker is used only when the user chose it; a chosen piano that is
/// not available is an error, never a silent switch to the speaker.
public enum DemoRoute: Equatable, Sendable {
    case speaker
    case device(Int32)
    case unavailable(Int32)

    /// `selected` is the chosen MIDI destination (nil means the speaker); `available` lists the
    /// destinations present now.
    public init(selected: Int32?, available: [Int32]) {
        guard let selected else {
            self = .speaker
            return
        }
        self = available.contains(selected) ? .device(selected) : .unavailable(selected)
    }
}
