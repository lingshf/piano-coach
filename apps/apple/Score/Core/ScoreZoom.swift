/// Score zoom in percent (R8.11). 100% draws about two Verovio layout units per point; the systems
/// always reflow to the view's width, so a smaller zoom fits more measures in each system.
public enum ScoreZoom {
    public static let min = 50
    public static let max = 200
    public static let standard = 100

    /// The steps − and + (and ⌘− / ⌘+) move between.
    public static let steps = [50, 67, 75, 90, 100, 110, 125, 150, 175, 200]

    public static func clamp(_ percent: Double) -> Int {
        percent.isFinite ? Int(Swift.min(Double(max), Swift.max(Double(min), percent.rounded()))) : standard
    }

    /// The next step above `percent` (a value between steps goes to the step above it).
    public static func zoomIn(_ percent: Int) -> Int { steps.first { $0 > percent } ?? max }

    /// The next step below `percent`.
    public static func zoomOut(_ percent: Int) -> Int { steps.last { $0 < percent } ?? min }

    /// The Verovio page width (layout units, rounded to hundreds) for a view `points` wide at `percent`.
    public static func layoutWidth(forViewWidth points: Double, percent: Int) -> Int {
        let units = points * 2 * 100 / Double(clamp(Double(percent)))
        return Int(Swift.min(12000, Swift.max(500, units)) / 100) * 100
    }
}
