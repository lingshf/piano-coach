import Foundation
import Testing

@testable import Practice

@Suite("R10 mistake hotspots")
struct ReportFocusTests {
    /// Every case of the shared fixture: the hotspots summed over the sessions, and the section with its hands.
    @Test func hotspotsFixture() throws {
        let object = try Fixtures.json("hotspots/hotspots.json") as! [String: Any]
        #expect(object["rule"] as? String == "R10")
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count >= 17)
        for c in cases {
            let id = c["id"] as! String
            let score = try Fixtures.json(c["score"] as! String) as! [String: Any]
            let events = { (hands: HandSelection) in
                (score[hands.rawValue] as! [[String: Any]]).map(Fixtures.event)
            }
            let sessions = (c["sessions"] as! [[[String: Int]]]).map {
                $0.map { MeasureErrors(measure: $0["measure"]!, errors: $0["count"]!) }
            }
            let expected = c["expected"] as! [String: Any]
            let hotspots = Hotspots.ranked(sessions, pieceMeasures: Set(events(.both).map(\.measure)))
            let expectedHotspots = (expected["hotspots"] as! [[String: Int]]).map {
                MeasureErrors(measure: $0["measure"]!, errors: $0["count"]!)
            }
            #expect(hotspots == expectedHotspots, "\(id)")
            let hands = HandSelection(rawValue: c["hands"] as! String)!
            let target = Hotspots.target(hotspots, hands: hands, events: events)
            let section = (expected["section"] as? [String: Any]).map {
                Hotspots.Target(
                    hands: HandSelection(rawValue: $0["hands"] as! String)!,
                    section: Section(
                        from: $0["from"] as! Int, to: $0["to"] as! Int, fromOccurrence: $0["fromOccurrence"] as! Int),
                    firstEvent: $0["firstEvent"] as! Int, lastEvent: $0["lastEvent"] as! Int)
            }
            #expect(target == section, "\(id)")
            if sessions.count == 1 {
                let focus = ReportFocus(measureErrors: sessions[0], hands: hands, events: events)
                #expect(focus.mostMistakes == expectedHotspots && focus.target == section, "\(id) latest")
            }
            let cumulative = ReportFocus(sessions: sessions, hands: hands, events: events)
            #expect(cumulative.mostMistakes == expectedHotspots && cumulative.target == section, "\(id) cumulative")
        }
    }

    /// A wait and a tempo report with the same counts give the same list, section and label; a clean one none.
    @Test func waitAndTempoReportsOfferTheSameSection() {
        let events = { (_: HandSelection) in Self.plain(measures: 6) }
        let measureErrors = [MeasureErrors(measure: 3, errors: 1), MeasureErrors(measure: 5, errors: 2)]
        var wait = PracticeHistoryTests.waitReport()
        wait.measureErrors = measureErrors
        var tempo = PracticeHistoryTests.tempoReport
        tempo.measureErrors = measureErrors
        let fromWait = ReportFocus(report: wait, hands: .right, events: events)
        let fromTempo = ReportFocus(report: tempo, hands: .right, events: events)
        #expect(fromWait == fromTempo)
        #expect(fromWait.mostMistakes.map(\.measure) == [5, 3])
        #expect(fromWait.target == .init(hands: .right, section: Section(from: 2, to: 6), firstEvent: 2, lastEvent: 11))
        #expect(fromWait.rangeTitle == "m. 2–6")

        let clean = ReportFocus(report: PracticeHistoryTests.waitReport(), hands: .right, events: events)
        #expect(clean.mostMistakes.isEmpty && clean.target == nil && clean.rangeTitle == nil)
    }

    /// U4 (AC5): the range and the reported hands replace the current ones; the rest stays, and validation keeps
    /// the range.
    @Test func practisingARangeSetsSectionAndReportedHands() {
        let current = PracticeSettings(
            hands: .left, section: Section(from: 5, to: 8), mode: .tempo, tempoPercent: 75, metronome: false, goal: 2)
        let range = Section(from: 3, to: 3, fromOccurrence: 2)
        let next = current.practising(range, hands: .right)
        let expected = PracticeSettings(
            hands: .right, section: range, mode: .tempo, tempoPercent: 75, metronome: false, goal: 2)
        #expect(next == expected)
        #expect(next.validated(measures: 0...4) == next)
    }

    /// Two events in each of `measures` measures, no repeats.
    private static func plain(measures: Int) -> [ExpectedEvent] {
        (0..<measures * 2).map { ExpectedEvent(quarter: Double($0), measure: $0 / 2 + 1, beat: 1, pitches: [60]) }
    }
}
