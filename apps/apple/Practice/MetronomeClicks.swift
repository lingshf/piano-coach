/// Sounds a run's click schedule (R14): which click notes to start and stop as song time moves on.
///
/// Every click is a short, quiet note on the app's own audio, never on a MIDI instrument (R14.6): it is
/// released `lengthMs` after it starts, before the next click, and `releaseAll()` stops a click still
/// sounding when the clock stops (finish, pause, end, restart, metronome off). Only notes this value
/// started are ever released.
public struct MetronomeClicks: Sendable {
    public enum Action: Sendable, Equatable {
        case on(pitch: UInt8, velocity: UInt8)
        case off(pitch: UInt8)
    }

    /// The accent is a little higher and louder than the other clicks; both stay softer than the piano.
    public static let accentPitch: UInt8 = 96
    public static let clickPitch: UInt8 = 89
    public static let accentVelocity: UInt8 = 56
    public static let clickVelocity: UInt8 = 40
    public static let lengthMs = 60.0

    private var next = 0
    private var held: (pitch: UInt8, offAtMs: Double)?

    public init() {}

    public var sounding: UInt8? { held?.pitch }

    /// Clicks due by song time `songMs` from `schedule` (in time order). A click sounds only while it is
    /// current, before its release time (`timeMs + lengthMs`): when several came due since the last call
    /// only the latest can sound, and one already past its release time is skipped too, never played late.
    /// So a count-in click can't sound once the music has begun (R14.3), even after a long stall.
    public mutating func advance(songMs: Double, schedule: [MetronomePlan.Click]) -> [Action] {
        var actions: [Action] = []
        if let held, songMs >= held.offAtMs {
            actions.append(.off(pitch: held.pitch))
            self.held = nil
        }
        var due: MetronomePlan.Click?
        while next < schedule.count, schedule[next].timeMs <= songMs {
            due = schedule[next]
            next += 1
        }
        guard let due else { return actions }
        actions += releaseAll()
        let offAtMs = due.timeMs + Self.lengthMs
        guard songMs < offAtMs else { return actions }
        let pitch = due.accent ? Self.accentPitch : Self.clickPitch
        actions.append(.on(pitch: pitch, velocity: due.accent ? Self.accentVelocity : Self.clickVelocity))
        held = (pitch, offAtMs)
        return actions
    }

    /// Stops the click still sounding, if any.
    public mutating func releaseAll() -> [Action] {
        guard let held else { return [] }
        self.held = nil
        return [.off(pitch: held.pitch)]
    }
}
