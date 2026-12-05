import Foundation
import Testing

@testable import Practice

@Suite("R12 practise in chunks")
struct ChunksTests {
    /// Every case of the shared fixture: played measures, chunks, steps, each pass's move, the result and the record.
    @Test func chunksFixture() throws {
        let object = try Fixtures.json("chunks/chunks.json") as! [String: Any]
        #expect(object["rule"] as? String == "R12")
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count >= 10)
        for c in cases {
            let id = c["id"] as! String
            let score = try Fixtures.json(c["score"] as! String) as! [String: Any]
            let all = (score[c["hands"] as! String] as! [[String: Any]]).map(Fixtures.event)
            let events = Fixtures.section(c["section"]).map { Array(all[$0.bounds(in: all)!]) } ?? all
            let plan = ChunkPlan(events: events, goal: c["goal"] as! Int)
            let expected = c["expected"] as! [String: Any]
            #expect(events.count == expected["sectionEvents"] as? Int, "\(id) events")
            #expect(plan.playedMeasures.count == expected["playedMeasures"] as? Int, "\(id) played")
            let chunks = (expected["chunks"] as! [[String: Int]]).map(Self.span)
            #expect(plan.chunks == chunks, "\(id) chunks")
            let steps = (expected["steps"] as! [[String: Int]]).map {
                ChunkPlan.Step(
                    firstChunk: $0["firstChunk"]!, lastChunk: $0["lastChunk"]!, span: Self.span($0),
                    needed: $0["needed"]!)
            }
            #expect(plan.steps == steps, "\(id) steps")

            var progress = ChunkProgress(plan: plan)
            let passes = c["passes"] as! [[String: Int]]
            let expectedPasses = expected["passes"] as! [[String: Any]]
            #expect(passes.count == expectedPasses.count, "\(id) passes")
            for (pass, want) in zip(passes, expectedPasses) {
                #expect(!progress.finished, "\(id) finished early")
                #expect(progress.stepIndex + 1 == want["step"] as? Int, "\(id) step")
                let clean = pass["wrongNotes"] == 0
                #expect(clean == want["clean"] as? Bool, "\(id) clean")
                #expect(progress.finishPass(clean: clean).rawValue == want["move"] as? String, "\(id) move")
            }
            #expect(progress.result?.rawValue == expected["result"] as? String, "\(id) result")
            let data = try JSONSerialization.data(withJSONObject: expected["record"]!)
            #expect(progress.record == (try JSONDecoder().decode(ChunkProgress.Record.self, from: data)), "\(id) rec")
        }
    }

    /// The step part of the progress text (R12.7).
    @Test func title() {
        let events = (0..<16).map { ExpectedEvent(quarter: Double($0), measure: $0 / 2 + 1, beat: 1, pitches: [60]) }
        var progress = ChunkProgress(plan: ChunkPlan(events: events, goal: 3))
        #expect(progress.title == "Chunk 1 of 7 · m. 1–2")
        progress.finishPass(clean: true)
        progress.finishPass(clean: true)
        progress.finishPass(clean: true)
        progress.finishPass(clean: true)
        #expect(progress.title == "Chunk 3 of 7 · m. 1–4")
    }

    private static func span(_ row: [String: Int]) -> ChunkPlan.Span {
        ChunkPlan.Span(firstEvent: row["firstEvent"]!, lastEvent: row["lastEvent"]!, from: row["from"]!, to: row["to"]!)
    }
}
