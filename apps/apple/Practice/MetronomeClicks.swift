/// Metronome clicks for tempo mode (R6): which click notes to start and stop as song time moves on.
///
/// Every click is a short note: it is released `lengthMs` after its beat, before the next click starts,
/// and `releaseAll()` stops a click still sounding when the clock stops (finish, pause, end, restart,
/// metronome off). Only notes this value started are ever released.
public struct MetronomeClicks: Sendable {
    public enum Action: Sendable, Equatable {
        case on(pitch: UInt8, velocity: UInt8)
        case off(pitch: UInt8)
    }

    public static let accentPitch: UInt8 = 96
    public static let clickPitch: UInt8 = 89
    public static let lengthMs = 60.0

    private var nextBeat = 0
    private var held: (pitch: UInt8, offAtMs: Double)?

    public init() {}

    public var sounding: UInt8? { held?.pitch }

    /// Clicks for song time `songMs`: count-in beats always, later beats only with `metronome` on.
    /// Beats missed between two calls are skipped, not played late.
    public mutating func advance(songMs: Double, beatMs: Double, countInBeats: Int, metronome: Bool) -> [Action] {
        var actions: [Action] = []
        if let held, songMs >= held.offAtMs {
            actions.append(.off(pitch: held.pitch))
            self.held = nil
        }
        guard beatMs > 0, songMs >= 0 else { return actions }
        let beat = Int(songMs / beatMs)
        guard beat >= nextBeat else { return actions }
        nextBeat = beat + 1
        guard beat < countInBeats || metronome else { return actions }
        actions += releaseAll()
        let accent = beat % max(countInBeats, 1) == 0
        let pitch = accent ? Self.accentPitch : Self.clickPitch
        actions.append(.on(pitch: pitch, velocity: accent ? 110 : 70))
        held = (pitch, Double(beat) * beatMs + Self.lengthMs)
        return actions
    }

    /// Stops the click still sounding, if any.
    public mutating func releaseAll() -> [Action] {
        guard let held else { return [] }
        self.held = nil
        return [.off(pitch: held.pitch)]
    }
}
