import Foundation
import Testing

@testable import Practice

@Suite("R10 practise these measures")
struct ReportFocusTests {
    /// U1 (AC6): every case of the shared fixture.
    @Test func practiseMeasuresFixture() throws {
        let object = try Fixtures.json("report/practise-measures.json") as! [String: Any]
        #expect(object["focusMeasures"] as? Int == ReportFocus.focusMeasureCount)
        #expect(object["maxPlayedMeasures"] as? Int == ReportFocus.maxPlayedMeasures)
        let cases = object["cases"] as! [[String: Any]]
        #expect(cases.count == 27)
        for c in cases {
            let id = c["id"] as! String
            let focus = ReportFocus(
                scoreEvents: try Self.events(c), section: Fixtures.section(c["section"]),
                measureErrors: (c["measureErrors"] as! [[String: Int]]).map {
                    MeasureErrors(measure: $0["measure"]!, errors: $0["errors"]!)
                },
                wrongNoteEvents: c["wrongNoteEvents"] as! [Int])
            let expected = (c["expected"] as? [String: Int]).map {
                ReportFocus.Range(
                    section: Section(from: $0["from"]!, to: $0["to"]!, fromOccurrence: $0["fromOccurrence"]!),
                    firstEvent: $0["firstEvent"]!, lastEvent: $0["lastEvent"]!)
            }
            #expect(focus.range == expected, "\(id)")
        }
    }

    /// U2 (AC4): most errors first, ties by the first kept position, a measure with no kept record after those
    /// with one, then by number; at most three.
    @Test func mostMistakesRanksByCountThenFirstPositionThenNumber() {
        let events = Self.plain(measures: 6)
        let focus = ReportFocus(
            scoreEvents: events, section: nil,
            measureErrors: [
                .init(measure: 1, errors: 1), .init(measure: 2, errors: 2), .init(measure: 4, errors: 2),
                .init(measure: 5, errors: 2), .init(measure: 6, errors: 3),
            ],
            wrongNoteEvents: [0, 6, 7, 3])
        // Measure 5 has only uncapped errors: it sorts after 2 (position 3) and 4 (position 6).
        #expect(focus.mostMistakes.map(\.measure) == [6, 2, 4])
        #expect(focus.mostMistakes.map(\.errors) == [3, 2, 2])

        let noKept = ReportFocus(
            scoreEvents: events, section: nil,
            measureErrors: [.init(measure: 5, errors: 2), .init(measure: 3, errors: 2), .init(measure: 4, errors: 0)],
            wrongNoteEvents: [])
        #expect(noKept.mostMistakes.map(\.measure) == [3, 5])
        #expect(noKept.range == nil)
    }

    /// U3 (AC1, AC5 data): a wait and a tempo report with the same records give the same list, range and label.
    @Test func waitAndTempoReportsOfferTheSameRange() {
        let events = Self.plain(measures: 6)
        let measureErrors = [MeasureErrors(measure: 3, errors: 1), MeasureErrors(measure: 5, errors: 2)]
        var wait = PracticeHistoryTests.waitReport()
        wait.measureErrors = measureErrors
        wait.wrongNotes = [4, 8, 9].map {
            WrongNote(pass: 1, event: $0, measure: $0 / 2 + 1, beat: 1, expected: [60], played: 61)
        }
        var tempo = PracticeHistoryTests.tempoReport
        tempo.measureErrors = measureErrors
        tempo.wrongNotes = [4, 8, 9].map {
            TempoWrongNote(event: $0, measure: $0 / 2 + 1, beat: 1, expected: [60], played: 61)
        }
        let fromWait = ReportFocus(report: wait, scoreEvents: events, section: nil)
        let fromTempo = ReportFocus(report: tempo, scoreEvents: events, section: nil)
        #expect(fromWait == fromTempo)
        #expect(fromWait.mostMistakes.map(\.measure) == [5, 3])
        #expect(fromWait.range == .init(section: Section(from: 3, to: 5), firstEvent: 4, lastEvent: 9))
        #expect(fromWait.rangeTitle == "m. 3–5")

        // A clean report offers no range, so the report shows Again and Back only.
        let clean = ReportFocus(report: PracticeHistoryTests.waitReport(), scoreEvents: events, section: nil)
        #expect(clean.mostMistakes.isEmpty && clean.range == nil && clean.rangeTitle == nil)
    }

    /// U3: the label is the section's title form (R8.10), with the pass when it starts at a repeated one.
    @Test func theRangeLabelNamesARepeatedPass() throws {
        let events = try Self.events(["score": "synthetic-single-staff", "hands": "right"])
        let focus = ReportFocus(
            scoreEvents: events, section: nil, measureErrors: [.init(measure: 3, errors: 1)], wrongNoteEvents: [9])
        #expect(focus.range?.section == Section(from: 3, to: 3, fromOccurrence: 2))
        #expect(focus.rangeTitle == "m. 3 (time 2)–3")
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

    private static func events(_ c: [String: Any]) throws -> [ExpectedEvent] {
        if let inline = c["events"] as? [[String: Int]] {
            return inline.map {
                ExpectedEvent(measure: $0["measure"]!, beat: 1, pitches: [60], occurrence: $0["occurrence"]!)
            }
        }
        let score = c["score"] as! String
        let plain = "expected/\(score).expected-events.json"
        let path =
            FileManager.default.fileExists(atPath: Fixtures.root.appendingPathComponent(plain).path)
            ? plain : "complex/expected/\(score).expected-events.json"
        let object = try Fixtures.json(path) as! [String: Any]
        return (object[c["hands"] as! String] as! [[String: Any]]).map(Fixtures.event)
    }

    /// Two events in each of `measures` measures, no repeats.
    private static func plain(measures: Int) -> [ExpectedEvent] {
        (0..<measures * 2).map { ExpectedEvent(quarter: Double($0), measure: $0 / 2 + 1, beat: 1, pitches: [60]) }
    }
}
