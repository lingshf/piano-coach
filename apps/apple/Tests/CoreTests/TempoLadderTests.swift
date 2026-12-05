import Foundation
import Testing

@testable import Practice

@Suite("R11 tempo ladder")
struct TempoLadderTests {
    /// Every case of the shared fixture: each pass's step, percent, cleanness and move, then the record.
    @Test func ladderFixture() throws {
        let object = try Fixtures.json("ladder/ladder.json") as! [String: Any]
        #expect(object["rule"] as? String == "R11")
        #expect(object["steps"] as? [Int] == TempoLadder.stepPercents)
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count >= 13)
        for c in cases {
            let id = c["id"] as! String
            var ladder = TempoLadder(target: c["target"] as! Int)
            let expected = c["expected"] as! [String: Any]
            let expectedPasses = expected["passes"] as! [[String: Any]]
            let passes = c["passes"] as! [[String: Int]]
            #expect(passes.count == expectedPasses.count, "\(id)")
            for (pass, want) in zip(passes, expectedPasses) {
                #expect(!ladder.finished, "\(id) finished early")
                #expect(ladder.step == want["step"] as? Int, "\(id) step")
                #expect(ladder.percent == want["percent"] as? Int, "\(id) percent")
                let clean = pass["wrongNotes"] == 0 && pass["missed"] == 0
                #expect(clean == want["clean"] as? Bool, "\(id) clean")
                #expect(ladder.finishPass(clean: clean).rawValue == want["move"] as? String, "\(id) move")
            }
            #expect(ladder.finished == expected["finished"] as? Bool, "\(id) finished")
            let data = try JSONSerialization.data(withJSONObject: expected["ladder"]!)
            let record = try JSONDecoder().decode(TempoLadder.Record.self, from: data)
            #expect(ladder.record == record, "\(id) record")
        }
    }

    /// A session starts on the saved end step (R11.5), clamped; there is no record before a finished pass.
    @Test func startsOnTheSavedEndStep() {
        let ladder = TempoLadder(target: 75, startStep: 4)
        #expect(ladder.step == 4 && ladder.percent == 68 && ladder.record == nil)
        #expect(ladder.progress == "68 % · step 4 of 5")
        #expect(TempoLadder(target: 75, startStep: 9).step == 5)
        #expect(TempoLadder(target: 75, startStep: 0).step == 1)
    }

    /// The report text (R11.7), and a record without `reached` round-trips as null.
    @Test func recordSummaryAndCoding() throws {
        let record = TempoLadder.Record(target: 75, steps: [], reached: 68, complete: false, endStep: 4)
        #expect(record.summary == "Reached 68 % of 75 %")
        var none = record
        none.reached = nil
        #expect(none.summary == "Not yet reached the first step")
        let json = String(decoding: try JSONEncoder().encode(none), as: UTF8.self)
        let decoded = try JSONDecoder().decode(TempoLadder.Record.self, from: Data(json.utf8))
        #expect(decoded == none)
    }
}
