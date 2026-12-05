/// Durations as a clock in whole seconds, rounded down: "m:ss" under an hour, "h:mm:ss" from an hour on.
public enum ClockText {
    public static func of(seconds: Int) -> String {
        let s = max(0, seconds)
        let (hours, minutes, rest) = (s / 3600, s / 60 % 60, s % 60)
        let ss = rest < 10 ? "0\(rest)" : "\(rest)"
        guard hours > 0 else { return "\(minutes):\(ss)" }
        return "\(hours):\(minutes < 10 ? "0" : "")\(minutes):\(ss)"
    }

    public static func of(ms: Int64) -> String { of(seconds: Int(max(0, ms) / 1000)) }
}
