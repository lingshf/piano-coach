import Foundation

/// The hand a note is fingered with (docs/fingering.md "Hand").
public enum FingerHand: String, Sendable, Equatable {
    case right = "R"
    case left = "L"
}

/// A pitched note of a MusicXML score, as fingering sees it.
public struct FingeredNote: Sendable, Equatable {
    /// 0-based position among all `<note>` elements of the document (docs/fingering.md "Note index").
    public var index: Int
    /// The note's id in the copy Verovio reads: its own `id`, or `pcn<index>` (see `ScoreFingering.addingNoteIDs`).
    public var id: String
    /// `C4`, `F#4`, `Bb3`.
    public var pitch: String
    public var hand: FingerHand
    /// The first finger 1–5 of the score's own `<technical><fingering>`, if any.
    public var scoreFinger: Int?
    /// Whether the note starts a slur (`<notations><slur type="start"/>`): a phrase starts here.
    public var startsSlur = false
    /// The suggested finger (docs/fingering.md "Suggested fingering"), if the note gets one.
    public var suggestion: Int?
    /// Whether the suggestion is also shown with Key notes (`SparseFingering.keyNotes`).
    public var isKeyNote = false
}

/// How many finger numbers the score shows (docs/fingering.md "Sources and display").
public enum FingeringDisplayMode: String, Sendable, Equatable, CaseIterable {
    /// No finger numbers.
    case off
    /// The score's and the player's own, and suggestions on key notes only (the default).
    case keyNotes
    /// The score's and the player's own, and every suggestion.
    case all

    public static let defaultMode = FingeringDisplayMode.keyNotes

    /// The saved setting: `stored` (a raw value) if it is one, else the former on/off switch (on → Key notes,
    /// off → Off), else the default.
    public static func saved(_ stored: String?, legacyShow: Bool?) -> FingeringDisplayMode {
        if let stored, let mode = FingeringDisplayMode(rawValue: stored) { return mode }
        if let legacyShow { return legacyShow ? .keyNotes : .off }
        return defaultMode
    }
}

/// A finger the player set on a note, with the pitch it was set on; finger 0 shows no finger there.
public struct FingerMark: Sendable, Equatable, Codable {
    public var pitch: String
    public var finger: Int

    public init(pitch: String, finger: Int) {
        self.pitch = pitch
        self.finger = finger
    }
}

/// What a score shows: which finger numbers, and the player's marks on this piece by note index.
public struct FingerDisplay: Sendable, Equatable {
    public var mode: FingeringDisplayMode
    public var marks: [Int: FingerMark]

    public init(mode: FingeringDisplayMode, marks: [Int: FingerMark] = [:]) {
        self.mode = mode
        self.marks = marks
    }

    /// Whether any finger numbers are shown.
    public var show: Bool { mode != .off }
}

/// Where a shown finger comes from (docs/fingering.md "Sources and display").
public enum FingerSource: String, Sendable, Equatable {
    case mark, score, suggestion
}

/// A finger number drawn on the score.
public struct ShownFinger: Sendable, Equatable {
    public var index: Int
    public var noteID: String
    public var finger: Int
    public var hand: FingerHand
    public var source: FingerSource

    public init(index: Int, noteID: String, finger: Int, hand: FingerHand, source: FingerSource) {
        self.index = index
        self.noteID = noteID
        self.finger = finger
        self.hand = hand
        self.source = source
    }
}

/// Finger numbers of one MusicXML score (docs/fingering.md): the score's own, the suggested ones and, with the
/// player's marks, the one shown on each note. Guidance only; nothing here is graded.
public struct ScoreFingering: Sendable {
    /// Every pitched note, by note index.
    public let notes: [FingeredNote]
    /// The id of every `<note>` in the copy Verovio reads, by note index, and whether the score gave it.
    private let ids: [(id: String, own: Bool)]
    private let byID: [String: Int]

    /// Reads `musicXML`; `nil` when it is not `score-partwise` XML.
    public init?(musicXML: String) {
        guard let root = XMLNode.parse(Data(musicXML.utf8)), root.name == "score-partwise" else { return nil }
        let all = root.descendants("note")
        var used = Set(root.descendants("note").compactMap { $0.attributes["id"] })
        var ids: [(id: String, own: Bool)] = []
        var position: [ObjectIdentifier: Int] = [:]
        for (index, note) in all.enumerated() {
            position[ObjectIdentifier(note)] = index
            if let own = note.attributes["id"], !own.isEmpty {
                ids.append((own, true))
            } else {
                var id = "pcn\(index)"
                while used.contains(id) { id += "x" }
                used.insert(id)
                ids.append((id, false))
            }
        }
        var analysis = Analysis(ids: ids.map(\.id), position: position)
        for part in root.children where part.name == "part" {
            analysis.read(part)
        }
        notes = analysis.notes.sorted { $0.index < $1.index }
        self.ids = ids
        var byID: [String: Int] = [:]
        for (k, note) in notes.enumerated() { byID[note.id] = k }
        self.byID = byID
    }

    /// The notes that get a suggestion, in note order (what `fixtures/fingering/*.json` lists).
    public var suggestions: [FingeredNote] { notes.filter { $0.suggestion != nil } }

    /// The pitched note Verovio draws with `id`.
    public func note(id: String) -> FingeredNote? {
        byID[id].map { notes[$0] }
    }

    /// The finger shown on each note: the player's mark (if its pitch still matches; 0 shows none), else the
    /// score's own, else the suggestion (with Key notes, only on a key note). Empty when finger numbers are off.
    public func shown(_ display: FingerDisplay) -> [ShownFinger] {
        guard display.show else { return [] }
        return notes.compactMap { note in
            var finger = display.mode == .all || note.isKeyNote ? note.suggestion : nil
            var source = FingerSource.suggestion
            if let mark = display.marks[note.index], mark.pitch == note.pitch {
                finger = mark.finger
                source = .mark
            } else if let own = note.scoreFinger {
                finger = own
                source = .score
            }
            guard let finger, (1...5).contains(finger) else { return nil }
            return ShownFinger(index: note.index, noteID: note.id, finger: finger, hand: note.hand, source: source)
        }
    }

    /// `musicXML` (the text this was read from, or a copy with the same notes) with an `id` on every `<note>`
    /// that has none, so each note Verovio draws maps back to its index. `nil` if the notes found in the text
    /// do not match the ones read.
    public func addingNoteIDs(to musicXML: String) -> String? {
        let bytes = Array(musicXML.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + ids.count * 14)
        var i = 0
        var index = 0
        while i < bytes.count {
            guard bytes[i] == UInt8(ascii: "<") else {
                out.append(bytes[i])
                i += 1
                continue
            }
            let skip: [UInt8]? =
                if Self.starts(bytes, at: i, with: "<!--") {
                    Array("-->".utf8)
                } else if Self.starts(bytes, at: i, with: "<![CDATA[") {
                    Array("]]>".utf8)
                } else if Self.starts(bytes, at: i, with: "<?") {
                    Array("?>".utf8)
                } else if Self.starts(bytes, at: i, with: "<!") {
                    Array(">".utf8)
                } else {
                    nil
                }
            if let skip {
                let end = Self.find(skip, in: bytes, from: i + 2).map { $0 + skip.count } ?? bytes.count
                out.append(contentsOf: bytes[i..<end])
                i = end
                continue
            }
            if Self.starts(bytes, at: i, with: "<note"), i + 5 < bytes.count,
                [
                    UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: "/"),
                    UInt8(ascii: ">"),
                ].contains(bytes[i + 5])
            {
                guard index < ids.count else { return nil }
                out.append(contentsOf: bytes[i..<(i + 5)])
                if !ids[index].own {
                    out.append(contentsOf: Array(" id=\"\(ids[index].id)\"".utf8))
                }
                index += 1
                i += 5
                continue
            }
            out.append(bytes[i])
            i += 1
        }
        guard index == ids.count else { return nil }
        return String(decoding: out, as: UTF8.self)
    }

    private static func starts(_ bytes: [UInt8], at i: Int, with prefix: String) -> Bool {
        let p = Array(prefix.utf8)
        return i + p.count <= bytes.count && Array(bytes[i..<(i + p.count)]) == p
    }

    private static func find(_ needle: [UInt8], in bytes: [UInt8], from start: Int) -> Int? {
        guard !needle.isEmpty, bytes.count >= needle.count else { return nil }
        var i = start
        while i + needle.count <= bytes.count {
            if bytes[i] == needle[0], Array(bytes[i..<(i + needle.count)]) == needle { return i }
            i += 1
        }
        return nil
    }
}

// MARK: - Key notes

/// The suggestions shown with Key notes (docs/fingering.md "Sources and display"): per hand, over the events that
/// have a suggestion, one number on an event that starts the part, starts a slur, follows a rest or starts a new
/// hand position.
public enum SparseFingering {
    /// A suggested note of an event.
    public struct Note: Sendable, Equatable {
        public var index: Int
        /// The diatonic number `octave × 7 + step` (docs/fingering.md "Diatonic position"), not mirrored.
        public var diatonic: Int
        /// The MIDI key, to tell apart notes with the same diatonic number (C4 and C#4).
        public var midi: Int
        public var finger: Int
        /// Whether the note starts a slur (a phrase).
        public var startsSlur: Bool

        public init(index: Int, diatonic: Int, midi: Int, finger: Int, startsSlur: Bool = false) {
            self.index = index
            self.diatonic = diatonic
            self.midi = midi
            self.finger = finger
            self.startsSlur = startsSlur
        }
    }

    /// The notes of one hand that start together (docs/fingering.md "Events").
    public struct Event: Sendable, Equatable {
        /// The onset in divisions.
        public var onset: Int
        /// When the last of the hand's sounding notes starting at `onset` ends (tied continuations included; rests,
        /// grace and cue notes are silent and never count).
        public var end: Int
        /// The notes with a suggestion; empty for an event that only sounds (a tied continuation).
        public var notes: [Note]

        public init(onset: Int, end: Int, notes: [Note]) {
            self.onset = onset
            self.end = end
            self.notes = notes
        }
    }

    /// The note indices whose suggestion is shown with Key notes (docs/fingering.md "Sources and display"). In onset
    /// order, an event with suggestions is a key event when
    /// 1. it is the hand's first one;
    /// 2. it starts a phrase: one of its notes starts a slur;
    /// 3. it follows a rest: the latest `end` of the hand's earlier events is earlier than its onset (rests, grace
    ///    and cue notes never sound, so the caller leaves them out of `end`);
    /// 4. it starts a new hand position: its thumb position `T = d − (finger − 1)` of its lowest note in mirrored
    ///    `d` differs from the previous such event's (a thumb under, a crossover or a shift).
    /// A key event shows one number, on its outer note: the top for the right hand, the bottom for the left (with
    /// equal pitches, the first in note order).
    public static func keyNotes(hand: FingerHand, events: [Event]) -> Set<Int> {
        let sign = hand == .left ? -1 : 1
        /// Mirrored order: the thumb end first; equal pitches by note order.
        func mirroredBefore(_ a: Note, _ b: Note) -> Bool {
            (sign * a.diatonic, sign * a.midi, -a.index) < (sign * b.diatonic, sign * b.midi, -b.index)
        }
        var keys = Set<Int>()
        var soundsUntil: Int?
        var previousThumb: Int?
        for event in events.sorted(by: { $0.onset < $1.onset }) {
            let afterRest = soundsUntil.map { $0 < event.onset } ?? true
            soundsUntil = max(soundsUntil ?? event.end, event.end)
            guard let thumbNote = event.notes.min(by: mirroredBefore),
                let shownNote = event.notes.max(by: mirroredBefore)
            else { continue }
            let thumb = sign * thumbNote.diatonic - (thumbNote.finger - 1)
            let startsPhrase = event.notes.contains { $0.startsSlur }
            if afterRest || startsPhrase || thumb != previousThumb {
                keys.insert(shownNote.index)
            }
            previousThumb = thumb
        }
        return keys
    }
}

// MARK: - Suggested fingering

/// Reads the parts of a score and suggests fingers (docs/fingering.md, mirroring fixtures/tools/gen_fingering.py).
private struct Analysis {
    let ids: [String]
    let position: [ObjectIdentifier: Int]
    var notes: [FingeredNote] = []

    private static let steps = Array("CDEFGAB")
    private static let risingCycle = [1, 2, 3, 1, 2, 3, 4]

    private static let semitones = [0, 2, 4, 5, 7, 9, 11]

    /// A pitched note waiting for its suggestion: where it is in `notes`, its diatonic number and MIDI key.
    private struct Pending {
        var slot: Int
        var diatonic: Int
        var midi: Int
    }

    init(ids: [String], position: [ObjectIdentifier: Int]) {
        self.ids = ids
        self.position = position
    }

    mutating func read(_ part: XMLNode) {
        let staves = part.descendants("staves").map { Int($0.text) ?? 1 }.max() ?? 1
        var clefF = false
        var events: [FingerHand: [Int: [Pending]]] = [.right: [:], .left: [:]]
        /// When the hand's played notes starting at each onset stop sounding.
        var soundsUntil: [FingerHand: [Int: Int]] = [.right: [:], .left: [:]]
        var furthest = 0
        for measure in part.children where measure.name == "measure" {
            let start = furthest
            var pos = 0
            var last = start
            for element in measure.children {
                switch element.name {
                case "attributes":
                    for clef in element.children where clef.name == "clef" {
                        if (clef.attributes["number"] ?? "1") == "1" {
                            clefF = clef.child("sign")?.text == "F"
                        }
                    }
                case "backup":
                    pos -= Self.duration(element)
                case "forward":
                    pos += Self.duration(element)
                    furthest = max(furthest, start + pos)
                case "note":
                    let onset: Int
                    if element.child("chord") != nil {
                        onset = last
                    } else {
                        onset = start + pos
                        last = onset
                        if element.child("grace") == nil {
                            pos += Self.duration(element)
                        }
                    }
                    furthest = max(furthest, start + pos)
                    guard let pitch = element.child("pitch"), let (name, diatonic, midi) = Self.pitch(pitch),
                        let index = position[ObjectIdentifier(element)]
                    else { continue }
                    let hand: FingerHand =
                        staves >= 2
                        ? ((element.child("staff")?.text ?? "1") == "1" ? .right : .left)
                        : (clefF ? .left : .right)
                    notes.append(
                        FingeredNote(
                            index: index, id: ids[index], pitch: name, hand: hand,
                            scoreFinger: Self.scoreFinger(element), startsSlur: Self.startsSlur(element)))
                    // Rests, grace and cue notes are silent: they never count as sounding.
                    if element.child("grace") == nil, element.child("cue") == nil {
                        let end = onset + Self.duration(element)
                        soundsUntil[hand, default: [:]][onset] = max(soundsUntil[hand]?[onset] ?? end, end)
                    }
                    if Self.fingerable(element) {
                        events[hand, default: [:]][onset, default: []].append(
                            Pending(slot: notes.count - 1, diatonic: diatonic, midi: midi))
                    }
                default:
                    break
                }
            }
        }
        for hand in [FingerHand.right, .left] {
            let byOnset = events[hand] ?? [:]
            suggest(sign: hand == .left ? -1 : 1, events: byOnset.keys.sorted().map { byOnset[$0]! })
            markKeyNotes(hand: hand, events: byOnset, soundsUntil: soundsUntil[hand] ?? [:])
        }
    }

    /// Sets `isKeyNote` on the suggestions `SparseFingering` picks for `hand`.
    private mutating func markKeyNotes(hand: FingerHand, events: [Int: [Pending]], soundsUntil: [Int: Int]) {
        let onsets = Set(events.keys).union(soundsUntil.keys)
        let sparse = onsets.map { onset in
            SparseFingering.Event(
                onset: onset, end: soundsUntil[onset] ?? onset,
                notes: (events[onset] ?? []).compactMap { pending in
                    let note = notes[pending.slot]
                    return note.suggestion.map {
                        SparseFingering.Note(
                            index: note.index, diatonic: pending.diatonic, midi: pending.midi, finger: $0,
                            startsSlur: note.startsSlur)
                    }
                })
        }
        let keys = SparseFingering.keyNotes(hand: hand, events: sparse)
        for event in events.values {
            for pending in event where keys.contains(notes[pending.slot].index) {
                notes[pending.slot].isKeyNote = true
            }
        }
    }

    private mutating func suggest(sign: Int, events: [[Pending]]) {
        var segment: [[Pending]] = []
        func flush(_ analysis: inout Analysis) {
            let fingers = Self.segment(segment.map { sign * $0[0].diatonic })
            for (event, finger) in zip(segment, fingers) {
                for note in event { analysis.notes[note.slot].suggestion = finger }
            }
            segment.removeAll()
        }
        for event in events {
            let ds = event.map { sign * $0.diatonic }
            if Set(ds).count == 1 {
                segment.append(event)
                continue
            }
            flush(&self)
            if let fingers = Self.chord(ds) {
                for (note, d) in zip(event, ds) { notes[note.slot].suggestion = fingers[d] }
            }
        }
        flush(&self)
    }

    /// Chord shapes (docs/fingering.md "Chords"); `nil` for more than five distinct diatonic numbers.
    static func chord(_ ds: [Int]) -> [Int: Int]? {
        let distinct = Set(ds).sorted()
        guard distinct.count <= 5, let d0 = distinct.first, let top = distinct.last else { return nil }
        let span = top - d0
        var result: [Int: Int] = [:]
        var previous = 0
        for (i, d) in distinct.enumerated() {
            var finger = span <= 4 ? 1 + (d - d0) : 1 + (8 * (d - d0) + span) / (2 * span)
            finger = min(max(finger, previous + 1), 5 - (distinct.count - 1 - i))
            result[d] = finger
            previous = finger
        }
        return result
    }

    static func rising(_ n: Int) -> [Int] {
        var fingers = (0..<n).map { risingCycle[$0 % 7] }
        if n >= 2, fingers[n - 1] == 1, [3, 4].contains(fingers[n - 2]) {
            fingers[n - 1] = fingers[n - 2] + 1
        }
        return fingers
    }

    /// One melodic segment of single-pitch events (mirrored diatonic numbers): scale runs, then hand positions.
    static func segment(_ ds: [Int]) -> [Int] {
        let n = ds.count
        var fingers = [Int](repeating: 0, count: n)
        var inRun = [Bool](repeating: false, count: n)
        var i = 0
        while i < n - 1 {
            let step = ds[i + 1] - ds[i]
            var j = i + 1
            let scaleStep = step == 1 || step == -1
            if scaleStep {
                while j + 1 < n, ds[j + 1] - ds[j] == step { j += 1 }
            }
            if scaleStep, j - i + 1 >= 6 {
                var run = rising(j - i + 1)
                if step == -1 { run.reverse() }
                fingers.replaceSubrange(i...j, with: run)
                for k in i...j { inRun[k] = true }
                i = j + 1
            } else {
                i += 1
            }
        }
        var thumb: Int?
        for i in 0..<n {
            if inRun[i] {
                thumb = i + 1 == n || !inRun[i + 1] ? ds[i] - (fingers[i] - 1) : nil
                continue
            }
            if thumb == nil || !(thumb! <= ds[i] && ds[i] <= thumb! + 4) {
                var low = ds[i]
                var high = ds[i]
                var k = i + 1
                while k < n, !inRun[k], max(high, ds[k]) - min(low, ds[k]) <= 4 {
                    low = min(low, ds[k])
                    high = max(high, ds[k])
                    k += 1
                }
                thumb = low
            }
            fingers[i] = 1 + ds[i] - thumb!
        }
        return fingers
    }

    private static func fingerable(_ note: XMLNode) -> Bool {
        guard note.child("pitch") != nil, note.child("grace") == nil, note.child("cue") == nil else { return false }
        let ties = Set(note.children.filter { $0.name == "tie" }.compactMap { $0.attributes["type"] })
        return !(ties.contains("stop") && !ties.contains("start"))
    }

    private static func duration(_ element: XMLNode) -> Int {
        Int(element.child("duration")?.text ?? "") ?? 0
    }

    /// The pitch name (`F#4`), diatonic number and MIDI key, or `nil` for a pitch without a usable step and octave.
    private static func pitch(_ pitch: XMLNode) -> (String, Int, Int)? {
        guard let stepText = pitch.child("step")?.text, stepText.count == 1,
            let step = steps.firstIndex(of: Character(stepText)), let octaveText = pitch.child("octave")?.text,
            let octave = Int(octaveText)
        else { return nil }
        let alter = max(-2, min(2, Int(Double(pitch.child("alter")?.text ?? "0") ?? 0)))
        let accidental = alter > 0 ? String(repeating: "#", count: alter) : String(repeating: "b", count: -alter)
        return ("\(stepText)\(accidental)\(octaveText)", octave * 7 + step, (octave + 1) * 12 + semitones[step] + alter)
    }

    /// Whether the note's `<notations>` start a slur.
    private static func startsSlur(_ note: XMLNode) -> Bool {
        note.children.contains { notations in
            notations.name == "notations"
                && notations.children.contains { $0.name == "slur" && $0.attributes["type"] == "start" }
        }
    }

    /// The first finger 1–5 written in the note's `<fingering>` ("1", or "2-1" for a substitution).
    private static func scoreFinger(_ note: XMLNode) -> Int? {
        for fingering in note.descendants("fingering") {
            if let first = fingering.text.first, let digit = first.wholeNumberValue, (1...5).contains(digit) {
                return digit
            }
        }
        return nil
    }
}

// MARK: - Finger numbers in Verovio's MEI

/// Writes finger numbers into the MEI Verovio exports, as `<fing>` control events Verovio engraves: right hand
/// above the staff, left hand below. A suggestion's id starts with `pcfs-`, so it can be drawn lighter.
public enum FingeringMEI {
    /// The id of the `<fing>` drawn for `finger`.
    public static func id(for finger: ShownFinger) -> String {
        (finger.source == .suggestion ? "pcfs-" : "pcf-") + finger.noteID
    }

    /// The note a `<fing>` id written here belongs to.
    public static func noteID(ofFingering id: String) -> String? {
        if id.hasPrefix("pcfs-") { return String(id.dropFirst(5)) }
        if id.hasPrefix("pcf-") { return String(id.dropFirst(4)) }
        return nil
    }

    /// Whether `id` is a suggestion's `<fing>`.
    public static func isSuggestion(_ id: String) -> Bool { id.hasPrefix("pcfs-") }

    /// `mei` without any `<fing>` or `<fingGrp>` (the score's own are shown through `ScoreFingering.shown`).
    public static func stripped(_ mei: String) -> String {
        var out = ""
        var rest = mei[...]
        while let open = rest.range(of: "<fing") {
            out += rest[..<open.lowerBound]
            let after = rest[open.upperBound...]
            let isGroup = after.hasPrefix("Grp")
            let nameEnd = isGroup ? after.index(after.startIndex, offsetBy: 3) : after.startIndex
            guard nameEnd < after.endIndex, " \t\r\n/>".contains(after[nameEnd]),
                let tagEnd = after[nameEnd...].firstIndex(of: ">")
            else {
                out += rest[open]
                rest = after
                continue
            }
            rest = after[after.index(after: tagEnd)...]
            if !isGroup, after[..<tagEnd].last != "/" {
                guard let close = rest.range(of: "</fing>") else { continue }
                rest = rest[close.upperBound...]
            }
        }
        out += rest
        return out.replacingOccurrences(of: "</fingGrp>", with: "")
    }

    /// `mei` without its own `<fing>` and with one for each of `fingers` at the end of its note's measure.
    /// Fingers on notes `index` does not place in a measure are left out.
    public static func decorated(_ mei: String, fingers: [ShownFinger], index: MEIIndex) -> String {
        var byMeasure: [Int: String] = [:]
        for finger in fingers {
            guard let measure = index.measureOrdinalOfNote[finger.noteID] else { continue }
            let staff = index.staffOfNote[finger.noteID].map { #" staff="\#($0)""# } ?? ""
            let place = finger.hand == .right ? "above" : "below"
            byMeasure[measure, default: ""] +=
                ##"<fing xml:id="\##(escaped(id(for: finger)))" startid="#\##(escaped(finger.noteID))""##
                + #"\#(staff) place="\#(place)">\#(finger.finger)</fing>"#
        }
        let text = stripped(mei)
        guard !byMeasure.isEmpty else { return text }
        var out = ""
        out.reserveCapacity(text.utf8.count + byMeasure.values.reduce(0) { $0 + $1.utf8.count })
        var rest = text[...]
        var ordinal = 0
        while let close = rest.range(of: "</measure>") {
            out += rest[..<close.lowerBound]
            if let fings = byMeasure[ordinal] { out += fings }
            out += rest[close]
            rest = rest[close.upperBound...]
            ordinal += 1
        }
        out += rest
        return out
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
    }
}

// MARK: - Tapping a note

extension ScorePage {
    /// The note a tap at `point` (page units) means: the nearest finger number or note within `slop`, if
    /// `accepts` takes its note. A finger number counts as its note.
    public func fingerTarget(at point: Point, slop: Double, accepts: (String) -> Bool) -> String? {
        var best: (id: String, distance: Double)?
        func consider(_ id: String, _ box: Rect) {
            let dx = max(box.minX - point.x, 0, point.x - box.maxX)
            let dy = max(box.minY - point.y, 0, point.y - box.maxY)
            let distance = (dx * dx + dy * dy).squareRoot()
            guard distance <= slop, distance < (best?.distance ?? .infinity), accepts(id) else { return }
            best = (id, distance)
        }
        for spot in fingerings {
            if let id = FingeringMEI.noteID(ofFingering: spot.id) { consider(id, spot.box) }
        }
        for (id, box) in noteBounds.sorted(by: { $0.key < $1.key }) {
            consider(id, box)
        }
        return best?.id
    }

    /// The finger numbers whose middle lies within `area` (page units), e.g. the current system's extent.
    public func fingerings(in area: Rect) -> [FingerSpot] {
        fingerings.filter { spot in
            let x = spot.box.minX + spot.box.width / 2
            let y = spot.box.minY + spot.box.height / 2
            return x >= area.minX && x <= area.maxX && y >= area.minY && y <= area.maxY
        }
    }
}
