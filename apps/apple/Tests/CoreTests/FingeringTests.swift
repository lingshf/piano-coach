import Foundation
import ScoreCore
import Testing

/// A25 / S6: suggested fingering, the shown finger, the per-piece marks file and the MEI Verovio engraves.
struct FingeringTests {
    static let cases = [
        "c-major-scale", "twinkle", "ode-to-joy", "minuet-in-g", "fur-elise", "canon-in-d", "satie-gymnopedie-1",
        "chopin-nocturne-op9-no2", "synthetic-fingering",
    ]

    static func fingering(_ score: String) throws -> ScoreFingering {
        let text = try ScoreImport.decodeMusicXML(Fixtures.data(score))
        return try #require(ScoreFingering(musicXML: text), "\(score)")
    }

    @Test(arguments: cases)
    func suggestionsMatchTheSharedFixtures(name: String) throws {
        let object = try Fixtures.json("fingering/\(name).json") as! [String: Any]
        let fingering = try Self.fingering(object["score"] as! String)
        let want = (object["notes"] as! [[String: Any]]).map {
            "\($0["index"] as! Int) \($0["pitch"] as! String) \($0["hand"] as! String) \($0["finger"] as! Int)"
        }
        let got = fingering.suggestions.map { "\($0.index) \($0.pitch) \($0.hand.rawValue) \($0.suggestion!)" }
        #expect(got.count == want.count, "\(name)")
        for (g, w) in zip(got, want) where g != w {
            Issue.record("\(name): got \(g), want \(w)")
            break
        }
    }

    @Test(arguments: Fixtures.scores)
    func everyBuiltInScoreGetsSuggestionsOnBothHands(name: String) throws {
        let fingering = try Self.fingering("scores/\(name).musicxml")
        #expect(fingering.suggestions.allSatisfy { (1...5).contains($0.suggestion!) })
        #expect(fingering.suggestions.contains { $0.hand == .right }, "\(name)")
    }

    @Test func aMarkWinsOverTheScoreWhichWinsOverTheSuggestion() throws {
        let fingering = try Self.fingering("fingering/scores/synthetic-fingering.musicxml")
        let own = try #require(fingering.notes.first { $0.scoreFinger != nil })
        #expect(own.scoreFinger == 3 && own.hand == .left)
        let first = fingering.notes[0]
        #expect(first.pitch == "C4" && first.suggestion == 1)

        var shown = fingering.shown(FingerDisplay(show: true))
        #expect(shown.first { $0.index == own.index }?.source == .score)
        #expect(shown.first { $0.index == own.index }?.finger == 3)
        #expect(shown.first { $0.index == 0 }?.finger == 1)
        #expect(shown.first { $0.index == 0 }?.source == .suggestion)

        let marks: [Int: FingerMark] = [
            0: FingerMark(pitch: "C4", finger: 4),
            own.index: FingerMark(pitch: own.pitch, finger: 0),
            1: FingerMark(pitch: "E4", finger: 5),  // the note is a D4 now: the mark is ignored
        ]
        shown = fingering.shown(FingerDisplay(show: true, marks: marks))
        #expect(shown.first { $0.index == 0 }?.finger == 4)
        #expect(shown.first { $0.index == 0 }?.source == .mark)
        #expect(!shown.contains { $0.index == own.index }, "finger 0 shows no finger")
        #expect(shown.first { $0.index == 1 }?.source == .suggestion)
        #expect(fingering.shown(FingerDisplay(show: false, marks: marks)).isEmpty)
    }

    @Test func noteIDsAreAddedOnlyWhereMissing() throws {
        let text = """
            <?xml version="1.0"?>
            <!-- <note> in a comment -->
            <score-partwise><part-list/><part id="P1"><measure number="1">
            <note id="mine"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
            <note><rest/><duration>1</duration><notations><![CDATA[<note>]]></notations></note>
            <note default-x="3"><pitch><step>E</step><alter>-1</alter><octave>4</octave></pitch><duration>1</duration>
            <notehead>x</notehead></note>
            </measure></part></score-partwise>
            """
        let fingering = try #require(ScoreFingering(musicXML: text))
        #expect(fingering.notes.map(\.id) == ["mine", "pcn2"])
        #expect(fingering.notes.map(\.pitch) == ["C4", "Eb4"])
        let withIDs = try #require(fingering.addingNoteIDs(to: text))
        #expect(withIDs.contains(#"<note id="mine">"#))
        #expect(withIDs.contains(#"<note id="pcn1"><rest/>"#))
        #expect(withIDs.contains(#"<note id="pcn2" default-x="3">"#))
        #expect(withIDs.contains("<!-- <note> in a comment -->") && withIDs.contains("<![CDATA[<note>]]>"))
        let again = try #require(ScoreFingering(musicXML: withIDs))
        #expect(again.notes.map(\.id) == ["mine", "pcn2"])
        #expect(fingering.note(id: "pcn2")?.index == 2)
        #expect(fingering.addingNoteIDs(to: "<score-partwise/>") == nil, "other notes")
        #expect(ScoreFingering(musicXML: "<score-timewise/>") == nil)
    }

    @Test func fingersAreWrittenIntoTheirMeasuresInTheMEI() throws {
        let raw = try String(decoding: Fixtures.data("verovio/c-major-scale.mei"), as: UTF8.self)
        let mei = try MEIIndex(mei: Data(raw.utf8))
        let first = try #require(mei.measureOrdinalOfNote.min { $0.value < $1.value }?.key)
        let last = try #require(mei.measureOrdinalOfNote.max { $0.value < $1.value }?.key)
        let fingers = [
            ShownFinger(index: 0, noteID: first, finger: 1, hand: .right, source: .suggestion),
            ShownFinger(index: 1, noteID: last, finger: 4, hand: .left, source: .mark),
            ShownFinger(index: 2, noteID: "nowhere", finger: 2, hand: .right, source: .score),
        ]
        let withOld = raw.replacingOccurrences(of: "</measure>", with: #"<fing xml:id="old">9</fing></measure>"#)
        let decorated = FingeringMEI.decorated(withOld, fingers: fingers, index: mei)
        #expect(!decorated.contains("old"))
        let staff = try #require(mei.staffOfNote[first])
        #expect(
            decorated.contains(
                ##"<fing xml:id="pcfs-\##(first)" startid="#\##(first)" staff="\##(staff)" place="above">1</fing>"##
            ))
        #expect(decorated.contains(#"place="below">4</fing></measure>"#))
        #expect(!decorated.contains("nowhere"))
        let reread = try MEIIndex(mei: Data(decorated.utf8))
        #expect(reread.measureIDs == mei.measureIDs)
        #expect(FingeringMEI.noteID(ofFingering: FingeringMEI.id(for: fingers[0])) == first)
        #expect(FingeringMEI.isSuggestion(FingeringMEI.id(for: fingers[0])))
        #expect(FingeringMEI.noteID(ofFingering: "pcf-n1") == "n1" && !FingeringMEI.isSuggestion("pcf-n1"))
        #expect(
            FingeringMEI.stripped(##"<measure><fing xml:id="a" startid="#b"/></measure>"##) == "<measure></measure>")
    }

    @Test func engravedFingerNumbersAreFoundOnThePage() throws {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 500">
            <g class="system"><g class="measure" id="m1">
            <g class="note" id="n1"><path d="M10 10 L20 20"/></g>
            <g class="fing" id="pcfs-n1"><text x="100" y="200" font-size="40px"><tspan>2</tspan></text></g>
            </g></g></svg>
            """
        let page = try ScorePage(svg: Data(svg.utf8))
        #expect(page.fingerings.map(\.id) == ["pcfs-n1"])
        #expect(page.fingerings.first?.text == "2")
        #expect(page.fingerings.first?.box == Rect(x: 100, y: 168, width: 24, height: 40))
        #expect(page.items.last?.fingeringID == "pcfs-n1")
        #expect(page.items.first?.fingeringID == nil)

        let any: (String) -> Bool = { _ in true }
        #expect(page.fingerTarget(at: Point(110, 190), slop: 5, accepts: any) == "n1", "the finger number")
        #expect(page.fingerTarget(at: Point(22, 22), slop: 5, accepts: any) == "n1", "the note itself")
        #expect(page.fingerTarget(at: Point(500, 400), slop: 5, accepts: any) == nil)
        #expect(page.fingerTarget(at: Point(15, 15), slop: 5, accepts: { $0 != "n1" }) == nil)
        #expect(page.fingerings(in: Rect(x: 0, y: 0, width: 500, height: 500)).count == page.fingerings.count)
        #expect(page.fingerings(in: Rect(x: 0, y: 0, width: 50, height: 50)).isEmpty)
    }

    @Test func marksRoundTripAndSkipBadEntries() throws {
        var marks = FingerMarks()
        marks.set(3, piece: "twinkle", index: 4, pitch: "G4")
        marks.set(0, piece: "twinkle", index: 5, pitch: "A4")
        marks.set(2, piece: "pdmx/x", index: 0, pitch: "C4")
        marks.set(nil, piece: "pdmx/x", index: 0, pitch: "C4")
        let data = try marks.encoded()
        #expect(
            String(decoding: data, as: UTF8.self)
                == #"{"pieces":{"twinkle":{"4":{"finger":3,"pitch":"G4"},"5":{"finger":0,"pitch":"A4"}}},"version":1}"#)
        #expect(try FingerMarks.decode(data) == marks)
        #expect(marks.marks(for: "pdmx/x").isEmpty)

        let mixed =
            #"{"version":1,"pieces":{"a":{"1":{"pitch":"C4","finger":2},"x":{"pitch":"C4","finger":1},"#
            + #""2":{"pitch":"D4","finger":9},"3":{"finger":1}}}}"#
        #expect(try FingerMarks.decode(Data(mixed.utf8)).marks(for: "a") == [1: FingerMark(pitch: "C4", finger: 2)])
        for bad in ["not json", #"{"version":2,"pieces":{}}"#, #"{"version":1}"#, #"{"version":1,"pieces":{"a":3}}"#] {
            #expect(throws: FingerMarksError.unreadable) { try FingerMarks.decode(Data(bad.utf8)) }
        }
    }

    @Test func anUnreadableMarksFileIsSetAsideAndANewOneSaved() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = FingerMarksFile(url: directory.appendingPathComponent("marks.json"))
        #expect(try file.load() == FingerMarks())

        var marks = FingerMarks()
        marks.set(1, piece: "twinkle", index: 0, pitch: "C4")
        try file.save(marks)
        #expect(try file.load() == marks)

        for kept in ["marks.json.unreadable", "marks.json.unreadable-1"] {
            try Data("{broken".utf8).write(to: file.url)
            #expect(throws: FingerMarksError.setAside(keptAs: kept)) { try file.load() }
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(kept).path))
            #expect(try file.load() == FingerMarks())
        }
    }
}
