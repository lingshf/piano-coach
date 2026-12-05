import Foundation
import ScoreCore
import Testing

@testable import Practice

@Suite("R8 complex scores")
struct ComplexScoreTests {
    static let scores = [
        "chopin-nocturne-op9-no2", "fur-elise", "satie-gymnopedie-1", "synthetic-ds-coda",
        "synthetic-nested-repeats", "synthetic-single-staff",
    ]

    private static func musicXML(_ path: String) throws -> String {
        String(decoding: try Fixtures.data(path), as: UTF8.self)
    }

    @Test(arguments: scores)
    func matchesExpectedEvents(score: String) throws {
        try Self.matches("complex/scores/\(score).musicxml", "complex/expected/\(score).expected-events.json")
    }

    /// R8.4 shared tie ends: a hidden note or one drawn on the tie end's notehead is held, not struck.
    @Test func sharedTieEndsAreHeldNotStruck() throws {
        try Self.matches("complex/ties/shared-tie-ends.musicxml", "complex/ties/shared-tie-ends.expected-events.json")
    }

    private static func matches(_ path: String, _ expected: String) throws {
        let score = path
        let performance = try #require(try PerformanceScore.parse(Self.musicXML(path)))
        let want = try Fixtures.json(expected) as! [String: Any]
        #expect(performance.tempo == (want["tempo"] as! NSNumber).doubleValue)
        let tempoMap = (want["tempoMap"] as! [[String: Any]]).map {
            TempoPoint(quarter: ($0["quarter"] as! NSNumber).doubleValue, bpm: ($0["bpm"] as! NSNumber).doubleValue)
        }
        #expect(performance.tempoMap == tempoMap)
        let measures = want["measures"] as! [[String: Any]]
        #expect(performance.measures.count == measures.count, "\(score)")
        for (got, row) in zip(performance.measures, measures) {
            #expect(got.measure == row["measure"] as! Int)
            #expect(got.occurrence == row["occurrence"] as! Int)
            #expect(got.quarter == (row["quarter"] as! NSNumber).doubleValue)
            #expect(got.length == (row["length"] as! NSNumber).doubleValue)
        }
        for hands in HandSelection.allCases {
            let events = performance.events(hands).map(\.event)
            let rows = (want[hands.rawValue] as! [[String: Any]]).map(Fixtures.event)
            #expect(events.count == rows.count, "\(score) \(hands)")
            for (got, row) in zip(events, rows) {
                // Fixtures round quarters and beats to 6 decimals.
                var got = got
                #expect(abs(got.quarter - row.quarter) < 1e-6 && abs(got.beat - row.beat) < 1e-6, "\(score) \(hands)")
                (got.timeMs, got.quarter, got.beat) = (0, row.quarter, row.beat)
                #expect(got == row, "\(score) \(hands) q\(row.quarter)")
            }
        }
    }

    @Test func rejectsAmbiguousStructuresWithTheirMeasure() throws {
        let want = try Fixtures.json("complex/rejected/rejected.json") as! [String: String]
        #expect(want.count == 4)
        for (name, message) in want {
            let text = try Self.musicXML("complex/rejected/\(name).musicxml")
            let error = #expect(throws: UnsupportedScore.self, "\(name)") { try PerformanceScore.parse(text) }
            #expect(error?.message == message)
        }
    }

    @Test func eventTimesFollowTheTempoMap() throws {
        let performance = try #require(
            try PerformanceScore.parse(Self.musicXML("complex/scores/synthetic-ds-coda.musicxml")))
        for e in performance.events(.both).map(\.event) {
            #expect(abs(e.timeMs - performance.tempoMap.milliseconds(atQuarter: e.quarter)) < 1e-9)
        }
        // 100 BPM for 9 quarters, then 80 BPM.
        #expect(abs(performance.tempoMap.milliseconds(atQuarter: 10) - (9 * 600 + 750)) < 1e-9)
    }

    /// Scores without repeats read the same under R8 as under R1, and the drawn notes link the same way.
    @Test(arguments: Fixtures.scores)
    func scoresWithoutRepeatsMatchRuleOne(score: String) throws {
        let performance = try #require(try PerformanceScore.parse(Self.musicXML("scores/\(score).musicxml")))
        #expect(!performance.hasRepeats)
        let (timemap, mei, pitches) = try Fixtures.verovio(score)
        for hands in HandSelection.allCases {
            let r1 = ExpectedEventBuilder.build(timemap: timemap, mei: mei, pitches: pitches, hands: hands)
            let r8 = PerformanceNoteIDs.resolve(
                performance.events(hands), score: performance, timemap: timemap, mei: mei, pitches: pitches)
            #expect(r8.count == r1.count, "\(score) \(hands)")
            for (a, b) in zip(r8, r1) {
                #expect(a.quarter == b.quarter && a.measure == b.measure && a.beat == b.beat, "\(score) \(hands)")
                #expect(a.pitches == b.pitches, "\(score) \(hands) q\(a.quarter)")
                #expect(Set(a.noteIDs) == Set(b.noteIDs), "\(score) \(hands) q\(a.quarter)")
            }
        }
    }

    @Test func sectionStartsAtTheChosenPass() throws {
        let performance = try #require(
            try PerformanceScore.parse(Self.musicXML("complex/scores/synthetic-ds-coda.musicxml")))
        let events = performance.events(.right).map(\.event)
        let second = Section(from: 1, to: 4, fromOccurrence: 2).select(events)
        #expect(second.first?.measure == 1 && second.first?.occurrence == 2)
        #expect(second.last?.measure == 4)
        #expect(Section(from: 1, to: 4, fromOccurrence: 9).select(events).isEmpty)
        // Without repeats the old measure filter applies, and an occurrence past 1 selects nothing.
        let plain = [
            ExpectedEvent(measure: 1, beat: 1, pitches: [60]), ExpectedEvent(measure: 2, beat: 1, pitches: [62]),
        ]
        #expect(Section(from: 2, to: 2).select(plain).map(\.measure) == [2])
        #expect(Section(from: 2, to: 2, fromOccurrence: 2).select(plain).isEmpty)
    }

    /// One-part score: `measures` are the raw contents of each `<measure>`, numbered from 1.
    private static func tiny(_ measures: [String]) -> String {
        let body = measures.enumerated().map { #"<measure number="\#($0 + 1)">\#($1)</measure>"# }.joined()
        return
            #"<score-partwise><part-list><score-part id="P1"/></part-list><part id="P1">\#(body)</part></score-partwise>"#
    }

    private static func note(_ step: String, _ duration: String = "1") -> String {
        "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration)</duration></note>"
    }

    @Test func sectionKeepsItsDirectionThroughRepeats() throws {
        let text = Self.tiny([
            #"<attributes><divisions>1</divisions></attributes><barline location="left"><repeat direction="forward"/></barline>"#
                + Self.note("C"),
            Self.note("D"),
            Self.note("E") + #"<barline location="right"><repeat direction="backward"/></barline>"#,
        ])
        let events = try #require(try PerformanceScore.parse(text)).events(.both).map(\.event)
        #expect(events.map(\.measure) == [1, 2, 3, 1, 2, 3])
        let picked = Section(from: 3, to: 2).select(events)
        #expect(picked.map { [$0.measure, $0.occurrence] } == [[3, 1], [1, 2], [2, 2]])
        #expect(Section(from: 3, to: 2, fromOccurrence: 2).select(events).isEmpty)
        #expect(Section(from: 3, to: 2).contains(measure: 2) && !Section(from: 3, to: 2).contains(measure: 1))

        let saved = try JSONEncoder().encode(Section(from: 3, to: 2))
        #expect(try JSONDecoder().decode(Section.self, from: saved) == Section(from: 3, to: 2))
        let explicit = Data(#"{"from":3,"to":2,"fromOccurrence":1}"#.utf8)
        #expect(try JSONDecoder().decode(Section.self, from: explicit).select(events) == picked)
    }

    @Test func numbersTooLargeToTimeAreRefusedNotTrapped() throws {
        let fine = Self.tiny([
            "<attributes><divisions>4000000007</divisions></attributes>" + Self.note("C"),
            "<attributes><divisions>4000000009</divisions></attributes>" + Self.note("D"),
        ])
        let error = #expect(throws: UnsupportedScore.self) { try PerformanceScore.parse(fine) }
        #expect(error?.message == "measure 2: durations cannot be timed exactly")

        let huge = String(repeating: "9", count: 400)
        for tempo in [huge, "inf", "nan", "1001"] {
            let text = Self.tiny([
                #"<attributes><divisions>1</divisions></attributes><sound tempo="\#(tempo)"/>"# + Self.note("C")
            ])
            let error = #expect(throws: UnsupportedScore.self, "\(tempo)") { try PerformanceScore.parse(text) }
            #expect(error?.message.hasPrefix("measure 1: tempo") == true, "\(tempo)")
        }
        let long = Self.tiny([
            "<attributes><divisions>1</divisions></attributes>" + Self.note("C", huge)
        ])
        #expect(throws: UnsupportedScore.self) { try PerformanceScore.parse(long) }

        let strange = Self.tiny([
            "<attributes><divisions>1</divisions></attributes>"
                + "<note><pitch><step>C</step><alter>1e300</alter><octave>4</octave></pitch><duration>1</duration></note>"
                + "<note><pitch><step>C</step><octave>\(Int.max)</octave></pitch><duration>1</duration></note>"
                + Self.note("G")
        ])
        let events = try #require(try PerformanceScore.parse(strange)).events(.both).map(\.event)
        #expect(events.map(\.pitches) == [[67]])
    }

    @Test func numbersAreReadExactlyOrRefusedNeverGuessed() throws {
        // Any number of decimal places is timed exactly (A17 3e81275 review: 7 places used to read as 0).
        let decimals = Self.tiny([
            "<attributes><divisions>1.0000000000</divisions></attributes>" + Self.note("C", "1.1234567")
                + Self.note("G")
        ])
        let events = try #require(try PerformanceScore.parse(decimals)).events(.both).map(\.event)
        #expect(events.map(\.pitches) == [[60], [67]])
        #expect(events.map(\.quarter) == [0, 1.1234567])

        let divided = Self.tiny([
            "<attributes><divisions>1.1234567</divisions></attributes>" + Self.note("C", "1.1234567")
                + Self.note("G")
        ])
        let quarters = try #require(try PerformanceScore.parse(divided)).events(.both).map(\.event.quarter)
        #expect(quarters == [0, 1])

        for bad in [
            "<attributes><divisions>x</divisions></attributes>" + Self.note("C"),
            "<attributes><divisions>0</divisions></attributes>" + Self.note("C"),
            "<attributes><divisions>1</divisions></attributes>" + Self.note("C", "x") + Self.note("G"),
            "<attributes><divisions>1</divisions></attributes>"
                + Self.note("C", "1." + String(repeating: "1", count: 30)),
        ] {
            let error = #expect(throws: UnsupportedScore.self, "\(bad)") {
                try PerformanceScore.parse(Self.tiny([bad]))
            }
            #expect(error?.message == "measure 1: durations cannot be timed exactly", "\(bad)")
        }

        let huge = String(repeating: "9", count: 400)
        let unreadable = Self.tiny([
            "<attributes><divisions>1</divisions></attributes>"
                + "<note><pitch><step>C</step><octave>\(huge)</octave></pitch><duration>1</duration></note>"
                + "<note><pitch><step>C</step></pitch><duration>1</duration></note>"
                + "<note><pitch><step>H</step><octave>4</octave></pitch><duration>1</duration></note>"
                + "<note><pitch><step>C</step><alter>x</alter><octave>4</octave></pitch><duration>1</duration></note>"
                + Self.note("G")
        ])
        let kept = try #require(try PerformanceScore.parse(unreadable)).events(.both).map(\.event)
        #expect(kept.map(\.pitches) == [[67]])
        #expect(kept.map(\.quarter) == [4])
    }

    /// Verovio draws a cross-staff note in its written layer and marks it with `@staff` on the note or its
    /// chord; it delays a principal after grace notes and may space irregular runs slightly differently.
    @Test func crossStaffAndShiftedNotesStillLink() throws {
        let note = { (step: String, octave: Int, duration: Int, staff: Int) in
            "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration>"
                + "<staff>\(staff)</staff></note>"
        }
        let text = Self.tiny([
            "<attributes><divisions>1</divisions><staves>2</staves></attributes>"
                + "<note><grace/><pitch><step>D</step><octave>5</octave></pitch><staff>1</staff></note>"
                + note("C", 5, 2, 1) + note("E", 5, 1, 1) + "<backup><duration>3</duration></backup>"
                + note("G", 3, 3, 2)
        ])
        let score = try #require(try PerformanceScore.parse(text))
        let mei = try MEIIndex(
            mei: Data(
                """
                <mei><music><scoreDef><staffGrp><staffDef n="1"/><staffDef n="2"/></staffGrp></scoreDef>
                <measure xml:id="m1" n="1"><staff n="1"><layer><note xml:id="g" grace="acc"/><note xml:id="c"/>
                <note xml:id="e"/><chord staff="2"><note xml:id="low"/></chord><note xml:id="x" staff="2"/>
                <note xml:id="after"/></layer></staff><staff n="2"><layer/></staff></measure></music></mei>
                """.utf8))
        #expect(mei.staffOfNote["low"] == 2 && mei.staffOfNote["x"] == 2)
        #expect(mei.staffOfNote["c"] == 1 && mei.staffOfNote["after"] == 1)
        let timemap = try TimemapEntry.decode(
            Data(
                """
                [{"tstamp":0,"qstamp":0,"measureOn":"m1","on":["g","low"]},
                {"tstamp":375,"qstamp":0.75,"on":["c"],"off":["g"]},
                {"tstamp":995,"qstamp":1.99,"on":["e"],"off":["c"]},
                {"tstamp":1500,"qstamp":3,"off":["e","low"]}]
                """.utf8))
        let pitches: [String: UInt8] = ["g": 74, "c": 72, "e": 76, "low": 55]
        let resolve = { (hands: HandSelection) in
            PerformanceNoteIDs.resolve(score.events(hands), score: score, timemap: timemap, mei: mei, pitches: pitches)
                .map(\.noteIDs)
        }
        #expect(resolve(.right) == [["c"], ["e"]])
        #expect(resolve(.left) == [["low"]])
    }

    /// Verovio can delay a principal after grace notes past the other hand's next notes (K545 m23): it still
    /// links, up to the next written onset of its own pitch.
    @Test func aGraceDelayedPrincipalLinksPastTheOtherHandsNextNote() throws {
        let note = { (step: String, octave: Int, duration: Int, staff: Int) in
            "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration>"
                + "<staff>\(staff)</staff></note>"
        }
        let text = Self.tiny([
            "<attributes><divisions>1</divisions><staves>2</staves></attributes>"
                + "<note><grace/><pitch><step>D</step><octave>5</octave></pitch><staff>1</staff></note>"
                + note("C", 5, 2, 1) + "<backup><duration>2</duration></backup>"
                + note("G", 3, 1, 2) + note("A", 3, 1, 2)
        ])
        let score = try #require(try PerformanceScore.parse(text))
        let mei = try MEIIndex(
            mei: Data(
                """
                <mei><music><scoreDef><staffGrp><staffDef n="1"/><staffDef n="2"/></staffGrp></scoreDef>
                <measure xml:id="m1" n="1"><staff n="1"><layer><note xml:id="g" grace="acc"/><note xml:id="c"/>
                </layer></staff><staff n="2"><layer><note xml:id="lo"/><note xml:id="la"/></layer></staff>
                </measure></music></mei>
                """.utf8))
        let timemap = try TimemapEntry.decode(
            Data(
                """
                [{"tstamp":0,"qstamp":0,"measureOn":"m1","on":["g","lo"]},
                {"tstamp":500,"qstamp":1,"on":["la"],"off":["lo"]},
                {"tstamp":625,"qstamp":1.25,"on":["c"],"off":["g"]},
                {"tstamp":1000,"qstamp":2,"off":["c","la"]}]
                """.utf8))
        let pitches: [String: UInt8] = ["g": 74, "c": 72, "lo": 55, "la": 57]
        let ids = PerformanceNoteIDs.resolve(
            score.events(.both), score: score, timemap: timemap, mei: mei, pitches: pitches
        )
        .map(\.noteIDs)
        #expect(ids == [["lo", "c"], ["la"]])
    }

    /// Verovio 6.4.1 can place a grace note of the principal's own pitch at the principal's written offset
    /// and delay the principal: the principal links to its own note, never to the grace glyph.
    @Test func aPrincipalNeverLinksToAGraceNoteOfTheSamePitch() throws {
        let text = Self.tiny([
            "<attributes><divisions>1</divisions></attributes>"
                + "<note><grace/><pitch><step>C</step><octave>4</octave></pitch></note>"
                + "<note><grace/><pitch><step>D</step><octave>4</octave></pitch></note>"
                + Self.note("C", "1") + Self.note("E")
        ])
        let score = try #require(try PerformanceScore.parse(text))
        let mei = try MEIIndex(
            mei: Data(
                """
                <mei><music><scoreDef><staffGrp><staffDef n="1"/></staffGrp></scoreDef>
                <measure xml:id="m1" n="1"><staff n="1"><layer><graceGrp><note xml:id="g1" grace="unacc"/>
                <chord grace="unacc"><note xml:id="g2"/></chord></graceGrp><note xml:id="c"/><note xml:id="e"/>
                </layer></staff></measure></music></mei>
                """.utf8))
        #expect(mei.graceNotes == ["g1", "g2"])
        let timemap = try TimemapEntry.decode(
            Data(
                """
                [{"tstamp":0,"qstamp":0,"measureOn":"m1","on":["g1"]},
                {"tstamp":125,"qstamp":0.25,"on":["g2"],"off":["g1"]},
                {"tstamp":250,"qstamp":0.5,"on":["c"],"off":["g2"]},
                {"tstamp":500,"qstamp":1,"on":["e"],"off":["c"]},
                {"tstamp":1000,"qstamp":2,"off":["e"]}]
                """.utf8))
        let pitches: [String: UInt8] = ["g1": 60, "g2": 62, "c": 60, "e": 64]
        let events = PerformanceNoteIDs.resolve(
            score.events(.both), score: score, timemap: timemap, mei: mei, pitches: pitches)
        #expect(events.map(\.noteIDs) == [["c"], ["e"]])
        #expect(events.map { Set($0.graces) } == [[60, 62], []])
        #expect(events.allSatisfy { $0.noteIDs.allSatisfy { !mei.graceNotes.contains($0) } })
    }

    @Test func sectionDecodesWithoutOccurrenceAndRejectsZero() throws {
        let old = try JSONDecoder().decode(Section.self, from: Data(#"{"from":5,"to":2}"#.utf8))
        #expect(old == Section(from: 2, to: 5))
        #expect(old.fromOccurrence == 1)
        let encoded = try JSONEncoder().encode(Section(from: 1, to: 3, fromOccurrence: 2))
        #expect(try JSONDecoder().decode(Section.self, from: encoded).fromOccurrence == 2)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Section.self, from: Data(#"{"from":1,"to":2,"fromOccurrence":0}"#.utf8))
        }
    }

    @Test func staffCountsMoveUpFrontForVerovioOnly() throws {
        let original = try Self.musicXML("complex/scores/synthetic-nested-repeats.musicxml")
        let rewritten = PerformanceScore.staffCountsUpFront(original)
        #expect(rewritten != original)
        let staves = try NSRegularExpression(pattern: #"<staves>\s*(\d+)\s*</staves>"#)
        let values = staves.matches(in: rewritten, range: NSRange(rewritten.startIndex..., in: rewritten)).map {
            (rewritten as NSString).substring(with: $0.range(at: 1))
        }
        #expect(!values.isEmpty && values.allSatisfy { $0 == "2" })
        let before = try #require(try PerformanceScore.parse(original))
        let after = try #require(try PerformanceScore.parse(rewritten))
        #expect(before.events(.both) == after.events(.both))
        #expect(
            PerformanceScore.staffCountsUpFront("<score-partwise><part-list/></score-partwise>")
                == "<score-partwise><part-list/></score-partwise>")
    }

    @Test func metronomeFollowsTempoChanges() throws {
        // 2 quarters at 60 BPM, then 120 BPM: after the 1-beat count-in, beat 3 comes 2.5 s into the song.
        let events = (0..<4).map { ExpectedEvent(quarter: Double($0), measure: 1, beat: Double($0) + 1, pitches: [60]) }
        let session = try TempoSession(
            events: events, tempoMap: [TempoPoint(quarter: 0, bpm: 60), TempoPoint(quarter: 2, bpm: 120)],
            countInBeats: 1)
        #expect(session.due == [1000, 2000, 3000, 3500])
        #expect(session.metronomeMs(atSongMs: 500) == 500)
        #expect(abs(session.metronomeMs(atSongMs: 3500) - 4000) < 1e-9)
    }
}
