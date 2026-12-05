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

        var shown = fingering.shown(FingerDisplay(mode: .all))
        #expect(shown.first { $0.index == own.index }?.source == .score)
        #expect(shown.first { $0.index == own.index }?.finger == 3)
        #expect(shown.first { $0.index == 0 }?.finger == 1)
        #expect(shown.first { $0.index == 0 }?.source == .suggestion)

        let marks: [Int: FingerMark] = [
            0: FingerMark(pitch: "C4", finger: 4),
            own.index: FingerMark(pitch: own.pitch, finger: 0),
            1: FingerMark(pitch: "E4", finger: 5),  // the note is a D4 now: the mark is ignored
        ]
        shown = fingering.shown(FingerDisplay(mode: .all, marks: marks))
        #expect(shown.first { $0.index == 0 }?.finger == 4)
        #expect(shown.first { $0.index == 0 }?.source == .mark)
        #expect(!shown.contains { $0.index == own.index }, "finger 0 shows no finger")
        #expect(shown.first { $0.index == 1 }?.source == .suggestion)
        #expect(fingering.shown(FingerDisplay(mode: .off, marks: marks)).isEmpty)
    }

    // MARK: Key notes

    typealias Note = SparseFingering.Note
    typealias Event = SparseFingering.Event

    /// A single right-hand note at `onset`, a quarter (1) long unless `end` says otherwise.
    static func single(_ index: Int, _ diatonic: Int, finger: Int, at onset: Int, end: Int? = nil) -> Event {
        Event(
            onset: onset, end: end ?? onset + 1,
            notes: [Note(index: index, diatonic: diatonic, midi: 60 + index, finger: finger)])
    }

    @Test func keyNotesAreThePhraseStartAndEachNewHandPosition() {
        // C D E with 1 2 3, then F on the thumb (thumb-under), G on 2: positions C, C, C, F, F.
        let events = [
            Self.single(0, 28, finger: 1, at: 0), Self.single(1, 29, finger: 2, at: 1),
            Self.single(2, 30, finger: 3, at: 2), Self.single(3, 31, finger: 1, at: 3),
            Self.single(4, 32, finger: 2, at: 4),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: events) == [0, 3])
        #expect(SparseFingering.keyNotes(hand: .right, events: events.reversed()) == [0, 3], "by onset")
        // Falling C5 B4 … with 5 4 3 2 1 then E4 on 3 (crossover): F4 is the thumb until E4 moves it to C4.
        let falling = zip([35, 34, 33, 32, 31, 30], [5, 4, 3, 2, 1, 3]).enumerated().map { k, pair in
            Self.single(k, pair.0, finger: pair.1, at: k)
        }
        #expect(SparseFingering.keyNotes(hand: .right, events: falling) == [0, 5])
        // A jump out of the position: G4 on 1 after C D on 1 2.
        let shift = [
            Self.single(0, 28, finger: 1, at: 0), Self.single(1, 29, finger: 2, at: 1),
            Self.single(2, 39, finger: 1, at: 2),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: shift) == [0, 2])
    }

    @Test func aKeyNoteFollowsEveryRestButNotATie() {
        // C D in position, a rest from 2 to 3, E in the same position: E starts a new phrase.
        let rest = [
            Self.single(0, 28, finger: 1, at: 0), Self.single(1, 29, finger: 2, at: 1),
            Self.single(2, 30, finger: 3, at: 3),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: rest) == [0, 2])
        // Legato (D ends where E starts), a long note over the gap, or a tied continuation: no rest.
        let legato = [
            Self.single(0, 28, finger: 1, at: 0), Self.single(1, 29, finger: 2, at: 1, end: 3),
            Self.single(2, 30, finger: 3, at: 3),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: legato) == [0])
        let long = [
            Self.single(0, 28, finger: 1, at: 0, end: 4), Self.single(1, 29, finger: 2, at: 1),
            Self.single(2, 30, finger: 3, at: 3),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: long) == [0])
        let tied = [
            Self.single(0, 28, finger: 1, at: 0), Self.single(1, 29, finger: 2, at: 1),
            Event(onset: 2, end: 3, notes: []), Self.single(2, 30, finger: 3, at: 3),
        ]
        #expect(SparseFingering.keyNotes(hand: .right, events: tied) == [0])
    }

    @Test func aKeyNoteStartsEverySlur() {
        // C D E F in one position; a slur starts on E: E is a phrase start, F is not.
        let events = [28, 29, 30, 31].enumerated().map { k, d in
            Event(
                onset: k, end: k + 1,
                notes: [Note(index: k, diatonic: d, midi: 60 + k, finger: k + 1, startsSlur: k == 2)])
        }
        #expect(SparseFingering.keyNotes(hand: .right, events: events) == [0, 2])
    }

    @Test func restsGracesAndCuesAreSilentInAScore() throws {
        // C D E(slur) D C D in one position (fingers 1 2 3 2 1 2) with a rest then a grace note before the first
        // D, a cue note before the second C, and a slur stop on the last D.
        func note(_ step: String, _ extra: String = "") -> String {
            "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration>\(extra)</note>"
        }
        let text = """
            <score-partwise><part-list/><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            \(note("C"))\(note("D"))\(note("E", #"<notations><slur type="start"/></notations>"#))
            <note><rest/><duration>1</duration></note>
            <note><grace/><pitch><step>G</step><octave>4</octave></pitch></note>
            \(note("D"))<note><cue/><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration></note>
            \(note("C"))\(note("D", #"<notations><slur type="stop"/></notations>"#))
            </measure></part></score-partwise>
            """
        let fingering = try #require(ScoreFingering(musicXML: text))
        #expect(fingering.suggestions.map { $0.suggestion! } == [1, 2, 3, 2, 1, 2])
        #expect(fingering.notes.filter(\.startsSlur).map(\.index) == [2])
        // C starts the part, E the slur, D follows the rest (the grace is silent), C follows the cue (silent too).
        #expect(fingering.notes.filter(\.isKeyNote).map(\.index) == [0, 2, 5, 7])
        #expect(fingering.shown(FingerDisplay(mode: .keyNotes)).map(\.index) == [0, 2, 5, 7])
    }

    @Test func unpitchedCueNotesAndCueRestsAreSilentToo() throws {
        // C, then an unpitched cue note and a cue rest filling the gap, then D and E legato: D follows a rest.
        let text = """
            <score-partwise><part-list/><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
            <note><cue/><unpitched><display-step>E</display-step><display-octave>4</display-octave></unpitched>
            <duration>1</duration></note>
            <note><cue/><rest/><duration>1</duration></note>
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note>
            <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration></note>
            </measure></part></score-partwise>
            """
        let fingering = try #require(ScoreFingering(musicXML: text))
        #expect(fingering.suggestions.map(\.index) == [0, 3, 4])
        #expect(fingering.notes.filter(\.isKeyNote).map(\.index) == [0, 3])
    }

    @Test func aGraceNoteDoesNotBridgeAGap() throws {
        // C, a one-beat gap (forward, no rest), a grace note, then D and E legato: D follows a rest.
        let text = """
            <score-partwise><part-list/><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
            <forward><duration>1</duration></forward>
            <note><grace/><pitch><step>G</step><octave>4</octave></pitch></note>
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note>
            <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration></note>
            </measure></part></score-partwise>
            """
        let fingering = try #require(ScoreFingering(musicXML: text))
        #expect(fingering.notes.filter(\.isKeyNote).map(\.index) == [0, 2])
    }

    @Test func aKeyChordShowsOneNumberAtTheOuterEdge() {
        // C4 E4 G4 (1 3 5), the same chord again, then F4 A4 C5: right hand shows the top note.
        func triad(_ first: Int, _ low: Int, at onset: Int) -> Event {
            Event(
                onset: onset, end: onset + 1,
                notes: [
                    Note(index: first, diatonic: low, midi: 60, finger: 1),
                    Note(index: first + 1, diatonic: low + 2, midi: 64, finger: 3),
                    Note(index: first + 2, diatonic: low + 4, midi: 67, finger: 5),
                ])
        }
        let right = [triad(0, 28, at: 0), triad(3, 28, at: 1), triad(6, 31, at: 2)]
        #expect(SparseFingering.keyNotes(hand: .right, events: right) == [2, 8])
        // Left hand C3 E3 G3 (5 3 1, mirrored thumb on G3): the bottom note, once.
        let left = [0, 1].map { k in
            Event(
                onset: k, end: k + 1,
                notes: [
                    Note(index: 3 * k, diatonic: 21, midi: 48, finger: 5),
                    Note(index: 3 * k + 1, diatonic: 23, midi: 52, finger: 3),
                    Note(index: 3 * k + 2, diatonic: 25, midi: 55, finger: 1),
                ])
        }
        #expect(SparseFingering.keyNotes(hand: .left, events: left) == [0])
        // C and C# share a diatonic number: the higher key is the top.
        let unison = Event(
            onset: 0, end: 1,
            notes: [
                Note(index: 0, diatonic: 28, midi: 60, finger: 1), Note(index: 1, diatonic: 28, midi: 61, finger: 1),
            ])
        #expect(SparseFingering.keyNotes(hand: .right, events: [unison]) == [1])
        #expect(SparseFingering.keyNotes(hand: .left, events: [unison]) == [0])
    }

    @Test func sharedLetterOuterNotesMatchTheSharedFixture() throws {
        // fixtures/fingering/outer: when chord notes share the outer letter, the higher key (right) or the lower
        // key (left) is outer; equal keys fall back to note order. Each event alone is a key event.
        let object = try Fixtures.json("fingering/outer/shared-letter.json") as! [String: Any]
        let fingering = try Self.fingering(object["score"] as! String)
        let byIndex = Dictionary(uniqueKeysWithValues: fingering.notes.map { ($0.index, $0) })
        for row in object["events"] as! [[String: Any]] {
            let hand = try #require(FingerHand(rawValue: row["hand"] as! String))
            let notes: [Note] = try (row["notes"] as! [Int]).map { index in
                let note = try #require(byIndex[index], "note \(index)")
                #expect(note.hand == hand, "note \(index)")
                let (diatonic, midi) = try #require(Self.key(note.pitch), "\(note.pitch)")
                return Note(index: index, diatonic: diatonic, midi: midi, finger: 1)
            }
            let outer = row["outer"] as! Int
            #expect(byIndex[outer]?.pitch == row["pitch"] as? String)
            #expect(SparseFingering.keyNotes(hand: hand, events: [Event(onset: 0, end: 1, notes: notes)]) == [outer])
            // In the score itself, a key event shows its number on the same note.
            let shown = notes.map(\.index).filter { byIndex[$0]!.isKeyNote }
            #expect(shown.isEmpty || shown == [outer], "event with outer \(outer)")
        }
    }

    /// The diatonic number and MIDI key of a pitch name such as `C#4` or `Eb3`.
    private static func key(_ pitch: String) -> (Int, Int)? {
        let steps = Array("CDEFGAB")
        let semitones = [0, 2, 4, 5, 7, 9, 11]
        guard let letter = pitch.first, let step = steps.firstIndex(of: letter),
            let octave = Int(pitch.drop(while: { !$0.isNumber && $0 != "-" }))
        else { return nil }
        let alter = pitch.filter { $0 == "#" }.count - pitch.dropFirst().filter { $0 == "b" }.count
        return (octave * 7 + step, (octave + 1) * 12 + semitones[step] + alter)
    }

    @Test func keyNotesShowFewerSuggestionsThanAllButEveryOwnFinger() throws {
        let scale = try Self.fingering("scores/c-major-scale.musicxml")
        // Right hand: C4 on the thumb, F4 under it, E4 crossing over on the way down; left hand: C3 only.
        #expect(scale.notes.filter(\.isKeyNote).map(\.index) == [0, 3, 4, 17])
        let keyNotes = scale.shown(FingerDisplay(mode: .keyNotes))
        #expect(keyNotes.map(\.index) == [0, 3, 4, 17])
        #expect(scale.shown(FingerDisplay(mode: .all)).count == scale.suggestions.count)
        let marked = scale.shown(FingerDisplay(mode: .keyNotes, marks: [1: FingerMark(pitch: "D4", finger: 4)]))
        #expect(marked.first { $0.index == 1 }?.source == .mark, "a mark shows with Key notes")

        let synthetic = try Self.fingering("fingering/scores/synthetic-fingering.musicxml")
        let own = try #require(synthetic.notes.first { $0.scoreFinger != nil })
        #expect(
            synthetic.shown(FingerDisplay(mode: .keyNotes)).contains { $0.index == own.index && $0.source == .score })
        for name in Fixtures.scores {
            let fingering = try Self.fingering("scores/\(name).musicxml")
            let key = fingering.shown(FingerDisplay(mode: .keyNotes)).filter { $0.source == .suggestion }
            #expect(!key.isEmpty && key.count < fingering.suggestions.count, "\(name): \(key.count)")
            let keyIndices = Set(fingering.notes.filter(\.isKeyNote).map(\.index))
            #expect(key.allSatisfy { keyIndices.contains($0.index) })
        }
    }

    @Test func theDisplaySettingMigratesTheOldSwitch() {
        #expect(FingeringDisplayMode.saved(nil, legacyShow: nil) == .keyNotes, "the default")
        #expect(FingeringDisplayMode.saved(nil, legacyShow: true) == .keyNotes, "on becomes Key notes")
        #expect(FingeringDisplayMode.saved(nil, legacyShow: false) == .off, "off stays Off")
        #expect(FingeringDisplayMode.saved("all", legacyShow: false) == .all, "a saved choice wins")
        #expect(FingeringDisplayMode.saved("off", legacyShow: nil) == .off)
        #expect(FingeringDisplayMode.saved("keyNotes", legacyShow: nil) == .keyNotes)
        #expect(FingeringDisplayMode.saved("sparse?", legacyShow: false) == .off, "an unknown value is ignored")
        #expect(FingerDisplay(mode: .off).show == false && FingerDisplay(mode: .keyNotes).show)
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
