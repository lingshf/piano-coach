import Foundation
import Testing

@testable import Practice

@Suite("R13 hands in turn")
struct HandsInTurnTests {
    /// Every case of the shared fixture: the stages, each pass's move, the result and the record.
    @Test func handsFixture() throws {
        let object = try Fixtures.json("hands/hands.json") as! [String: Any]
        #expect(object["rule"] as? String == "R13")
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count >= 8)
        for c in cases {
            let id = c["id"] as! String
            let score = try Fixtures.json(c["score"] as! String) as! [String: Any]
            func list(_ key: String) -> [ExpectedEvent] {
                (score[key] as? [[String: Any]] ?? []).map(Fixtures.event)
            }
            let plan = try #require(
                HandsPlan(
                    both: list("both"), right: list("right"), left: list("left"),
                    section: Fixtures.section(c["section"]), goal: c["goal"] as! Int), "\(id) plan")
            let expected = c["expected"] as! [String: Any]
            let stages = (expected["stages"] as! [[String: Any]]).map {
                HandsPlan.Stage(
                    hands: HandSelection(rawValue: $0["hands"] as! String)!, firstEvent: $0["firstEvent"] as! Int,
                    lastEvent: $0["lastEvent"] as! Int, needed: $0["needed"] as! Int)
            }
            #expect(plan.stages == stages, "\(id) stages")
            #expect(
                plan.stages.map(\.events) == (expected["stages"] as! [[String: Any]]).map { $0["events"] as! Int },
                "\(id) events")

            var progress = HandsProgress(plan: plan)
            let passes = c["passes"] as! [[String: Int]]
            let expectedPasses = expected["passes"] as! [[String: Any]]
            #expect(passes.count == expectedPasses.count, "\(id) passes")
            for (pass, want) in zip(passes, expectedPasses) {
                #expect(!progress.finished, "\(id) finished early")
                #expect(progress.stageIndex + 1 == want["stage"] as? Int, "\(id) stage")
                let clean = pass["wrongNotes"] == 0
                #expect(clean == want["clean"] as? Bool, "\(id) clean")
                #expect(progress.finishPass(clean: clean).rawValue == want["move"] as? String, "\(id) move")
            }
            #expect(progress.result?.rawValue == expected["result"] as? String, "\(id) result")
            let data = try JSONSerialization.data(withJSONObject: expected["record"]!)
            #expect(progress.record == (try JSONDecoder().decode(HandsProgress.Record.self, from: data)), "\(id) rec")
        }
    }

    /// The stage part of the progress text (R13.6).
    @Test func title() throws {
        let right = (0..<4).map { ExpectedEvent(quarter: Double($0), measure: 1, beat: 1, pitches: [72]) }
        let left = (0..<4).map { ExpectedEvent(quarter: Double($0), measure: 1, beat: 1, pitches: [48]) }
        let both = (0..<4).map { ExpectedEvent(quarter: Double($0), measure: 1, beat: 1, pitches: [48, 72]) }
        var progress = HandsProgress(
            plan: try #require(HandsPlan(both: both, right: right, left: left, section: nil, goal: 2)))
        #expect(progress.title == "Right hand · 1 of 3")
        progress.finishPass(clean: true)
        progress.finishPass(clean: true)
        #expect(progress.title == "Left hand · 2 of 3")
    }
}
