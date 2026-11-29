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

    static let names = ["chord-and-wrong-notes", "pause-and-partial-report", "section-streak"]

    init(_ name: String) throws {
        let object = try Fixtures.json("practice/\(name).json") as! [String: Any]
        self.name = name
        goal = object["goal"] as? Int
        section = (object["section"] as? [String: Int]).map { Section(from: $0["from"]!, to: $0["to"]!) }
        expected = (object["expected"] as! [[String: Any]]).map {
            ExpectedEvent(
                measure: $0["measure"] as! Int,
                beat: ($0["beat"] as! NSNumber).doubleValue,
                pitches: ($0["pitches"] as! [Int]).map { UInt8($0) }
            )
        }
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
