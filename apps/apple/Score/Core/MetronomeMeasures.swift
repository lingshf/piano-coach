import Practice

extension PerformanceScore {
    /// The played measures for the count-in and metronome (R14.1), in performance order.
    public var metronomeMeasures: [MetronomePlan.Measure] {
        measures.map {
            MetronomePlan.Measure(
                measure: $0.measure, occurrence: $0.occurrence, quarter: $0.quarter, length: $0.length)
        }
    }
}

extension ExpectedEventBuilder {
    /// A plain score's measures for the count-in and metronome (R14.1), one occurrence each: where each
    /// measure starts in the timemap and how long it is, to the next measure's start or, for the last one,
    /// its written meter (as `measureQuarters`). Measures of unknown length are left out.
    public static func metronomeMeasures(timemap: [TimemapEntry], mei: MEIIndex) -> [MetronomePlan.Measure] {
        var seen: Set<Int> = []
        var starts: [(measure: Int, quarter: Double)] = []
        for entry in timemap {
            if let id = entry.measureOn, let number = mei.measureNumberByID[id], seen.insert(number).inserted {
                starts.append((number, entry.qstamp))
            }
        }
        return starts.indices.compactMap { index in
            let start = starts[index]
            let next = starts[(index + 1)...].first { $0.quarter > start.quarter }
            guard let length = next.map({ $0.quarter - start.quarter }) ?? mei.meterQuartersOfMeasure[start.measure],
                length > 0
            else { return nil }
            return MetronomePlan.Measure(measure: start.measure, quarter: start.quarter, length: length)
        }
    }
}
