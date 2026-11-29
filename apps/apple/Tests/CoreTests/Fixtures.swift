import Foundation
import InputCore
import ScoreCore

@testable import Practice

/// Locates the shared cross-platform `fixtures/` folder at the repository root.
enum Fixtures {
    static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("fixtures")
    }()

    static let scores = ["c-major-scale", "twinkle", "ode-to-joy", "minuet-in-g", "fur-elise", "canon-in-d"]

    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appendingPathComponent(path))
    }

    static func json(_ path: String) throws -> Any {
        try JSONSerialization.jsonObject(with: data(path))
    }

    static func verovio(_ name: String) throws -> (timemap: [TimemapEntry], mei: MEIIndex, pitches: [String: UInt8]) {
        let timemap = try TimemapEntry.decode(data("verovio/\(name).timemap.json"))
        let mei = try MEIIndex(mei: data("verovio/\(name).mei"))
        let raw = try JSONDecoder().decode([String: Int].self, from: data("verovio/\(name).pitches.json"))
        return (timemap, mei, raw.mapValues { UInt8($0) })
    }

    /// An expected event row of a fixture (R1 or R8).
    static func event(_ row: [String: Any]) -> ExpectedEvent {
        ExpectedEvent(
            quarter: (row["quarter"] as? NSNumber)?.doubleValue ?? 0,
            measure: row["measure"] as! Int,
            beat: (row["beat"] as! NSNumber).doubleValue,
            pitches: (row["pitches"] as! [Int]).map { UInt8($0) },
            occurrence: row["occurrence"] as? Int ?? 1,
            graces: (row["graces"] as? [Int] ?? []).map { UInt8($0) },
            ornaments: (row["ornaments"] as? [Int] ?? []).map { UInt8($0) },
            arpeggio: row["arpeggio"] as? Bool ?? false
        )
    }

    static func section(_ object: Any?) -> Section? {
        (object as? [String: Int]).map {
            Section(from: $0["from"]!, to: $0["to"]!, fromOccurrence: $0["fromOccurrence"] ?? 1)
        }
    }
}

/// A `fixtures/practice/*.json` case.
struct PracticeFixture {
    struct Step {
        var t: Int64
        var type: String
        var pitch: UInt8?
        var velocity: UInt8?
        var result: String?
    }

    var name: String
    var goal: Int?
    var section: Section?
    var expected: [ExpectedEvent]
    var input: [Step]
    var reportAt: Int64
    var report: [String: Any]

    /// Paths under fixtures/ without `.json`: R1 cases and the R8 complex-score cases.
    static let names = [
        "practice/chord-and-wrong-notes", "practice/pause-and-partial-report", "practice/section-streak",
        "complex/practice/ds-coda-ornaments", "complex/practice/nested-grace-chord",
        "complex/practice/section-occurrence", "complex/practice/single-staff-dc",
    ]

    init(_ name: String) throws {
        let object = try Fixtures.json("\(name).json") as! [String: Any]
        self.name = name
        goal = object["goal"] as? Int
        section = Fixtures.section(object["section"])
        expected = (object["expected"] as! [[String: Any]]).map(Fixtures.event)
        input = (object["input"] as! [[String: Any]]).map {
            Step(
                t: Int64($0["t"] as! Int),
                type: $0["type"] as! String,
                pitch: ($0["pitch"] as? Int).map { UInt8($0) },
                velocity: ($0["velocity"] as? Int).map { UInt8($0) },
                result: $0["result"] as? String
            )
        }
        reportAt = Int64(object["reportAt"] as! Int)
        report = object["report"] as! [String: Any]
    }
}
