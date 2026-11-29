import Foundation
import Practice

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// One entry of Verovio's `renderToTimemap` output.
public struct TimemapEntry: Sendable, Decodable, Equatable {
    public var qstamp: Double
    public var tstamp: Double
    public var on: [String]?
    public var off: [String]?
    public var measureOn: String?
    public var tempo: Double?

    public static func decode(_ json: Data) throws -> [TimemapEntry] {
        try JSONDecoder().decode([TimemapEntry].self, from: json)
    }
}

/// What the expected-event rules need from Verovio's MEI export: staff and measure of every note,
/// measure numbers, and which notes end a tie.
public struct MEIIndex: Sendable {
    public private(set) var staffOfNote: [String: Int] = [:]
    public private(set) var measureOfNote: [String: Int] = [:]
    public private(set) var measureNumberByID: [String: Int] = [:]
    public private(set) var tieEnds: Set<String> = []
    /// Tie start note id -> tie end note id.
    public private(set) var tieTargets: [String: String] = [:]
    /// Written meter length in quarter notes of each measure number, from the meter in force.
    public private(set) var meterQuartersOfMeasure: [Int: Double] = [:]

    public init(mei: Data) throws {
        let delegate = Delegate()
        let parser = XMLParser(data: mei)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? CocoaError(.fileReadCorruptFile)
        }
        self = delegate.index
    }

    fileprivate init() {}

    private final class Delegate: NSObject, XMLParserDelegate {
        var index = MEIIndex()
        private var staff: Int?
        private var measure: Int?
        private var meterQuarters: Double?

        func parser(
            _ parser: XMLParser,
            didStartElement name: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            let id = attributes["xml:id"]
            switch name {
            case "measure":
                measure = attributes["n"].flatMap(Int.init)
                if let id, let measure {
                    index.measureNumberByID[id] = measure
                }
                if let measure, let meterQuarters, index.meterQuartersOfMeasure[measure] == nil {
                    index.meterQuartersOfMeasure[measure] = meterQuarters
                }
            case "meterSig":
                setMeter(count: attributes["count"], unit: attributes["unit"])
            case "scoreDef", "staffDef":
                setMeter(count: attributes["meter.count"], unit: attributes["meter.unit"])
            case "staff":
                staff = attributes["n"].flatMap(Int.init)
            case "note":
                if let id {
                    index.staffOfNote[id] = staff
                    index.measureOfNote[id] = measure
                }
            case "tie":
                if let start = attributes["startid"].map(Self.reference),
                    let end = attributes["endid"].map(Self.reference)
                {
                    index.tieEnds.insert(end)
                    index.tieTargets[start] = end
                }
            default:
                break
            }
        }

        /// A meter inside a measure changes that measure too.
        private func setMeter(count: String?, unit: String?) {
            guard let count = count.flatMap(Double.init), let unit = unit.flatMap(Double.init), count > 0, unit > 0
            else { return }
            meterQuarters = count * 4 / unit
            if let measure {
                index.meterQuartersOfMeasure[measure] = meterQuarters
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "staff" {
                staff = nil
            }
        }

        private static func reference(_ value: String) -> String {
            value.hasPrefix("#") ? String(value.dropFirst()) : value
        }
    }
}

/// Builds the ordered expected events for a hand selection (rule R1).
public enum ExpectedEventBuilder {
    /// Length in quarter notes of `measure`: from its start to the next measure's start in the
    /// timemap, or its written meter when no measure follows (the last measure). `nil` when unknown.
    public static func measureQuarters(_ measure: Int, timemap: [TimemapEntry], mei: MEIIndex) -> Double? {
        var starts: [(measure: Int, quarter: Double)] = []
        for entry in timemap {
            if let id = entry.measureOn, let number = mei.measureNumberByID[id] {
                starts.append((number, entry.qstamp))
            }
        }
        if let index = starts.firstIndex(where: { $0.measure == measure }),
            let next = starts[(index + 1)...].first(where: { $0.quarter > starts[index].quarter })
        {
            return next.quarter - starts[index].quarter
        }
        return mei.meterQuartersOfMeasure[measure]
    }

    public static func build(
        timemap: [TimemapEntry],
        mei: MEIIndex,
        pitches: [String: UInt8],
        hands: HandSelection
    ) -> [ExpectedEvent] {
        var measureStart: [Int: Double] = [:]
        for entry in timemap {
            if let id = entry.measureOn, let number = mei.measureNumberByID[id], measureStart[number] == nil {
                measureStart[number] = entry.qstamp
            }
        }
        var events: [ExpectedEvent] = []
        for entry in timemap {
            let ids = (entry.on ?? []).filter { id in
                guard let staff = mei.staffOfNote[id], hands.staves.contains(staff) else { return false }
                return !mei.tieEnds.contains(id) && pitches[id] != nil
            }
            guard let first = ids.first, let measure = mei.measureOfNote[first] else { continue }
            let start = measureStart[measure] ?? entry.qstamp
            events.append(
                ExpectedEvent(
                    quarter: entry.qstamp,
                    timeMs: entry.tstamp,
                    measure: measure,
                    beat: entry.qstamp - start + 1,
                    pitches: ids.compactMap { pitches[$0] },
                    noteIDs: ids
                )
            )
        }
        return events
    }
}
