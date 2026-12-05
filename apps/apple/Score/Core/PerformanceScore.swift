import Foundation
import Practice

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// A measure in performance order (R8.4): its written number, which time it is played, where it starts
/// in quarters and how long it is. `index` is the written `<measure>` element, counted from 0.
public struct PlayedMeasure: Sendable, Equatable {
    public var measure: Int
    public var occurrence: Int
    public var quarter: Double
    public var length: Double
    public var index: Int
}

/// An R8 expected event with the written position of its notes, for linking it to drawn notes.
public struct PerformanceEvent: Sendable, Equatable {
    public var event: ExpectedEvent
    /// Written `<measure>` element holding the onset, from 0.
    public var measureIndex: Int
    /// Onset in quarters from the start of that measure.
    public var offset: Double
    /// Staves of the piano part the event's notes are on (1 or 2).
    public var staves: [Int]
}

/// A repeat or jump structure that cannot be expanded unambiguously (R8.3); the score is rejected.
public struct UnsupportedScore: Error, Equatable, LocalizedError {
    public var message: String
    public var errorDescription: String? { message }
}

/// Expected events read straight from a `score-partwise` MusicXML file in performance order
/// (spec/matching-rules.md R8.1–R8.7): repeats, endings and D.C./D.S./Coda expanded, grace notes and
/// ornaments marked, and the score's tempo map. A port of fixtures/tools/gen_complex.py.
public struct PerformanceScore: Sendable {
    public static let defaultBpm = 120.0
    public static let maxMeasuresPlayed = 100_000

    /// The first marked tempo (R6 `markedBpm`), 120 if none.
    public let tempo: Double
    public let tempoMap: [TempoPoint]
    /// Played measures in performance order.
    public let measures: [PlayedMeasure]
    /// Number of written measures.
    public let writtenMeasures: Int
    /// Index of the piano part among the score's parts (R8.1).
    public let pianoPart: Int
    /// Staff count of each part, in order.
    public let partStaves: [Int]

    private let twoStaves: Bool
    let notes: [(quarter: Fraction, play: Int, note: Note)]

    /// Whether any measure is played more than once.
    public var hasRepeats: Bool { measures.contains { $0.occurrence > 1 } }

    /// Reads `musicXML`; `nil` when it is not `score-partwise` XML with measures (then R1 applies).
    /// - Throws: `UnsupportedScore` when its repeats or jumps cannot be expanded (R8.3).
    public static func parse(_ musicXML: String) throws(UnsupportedScore) -> PerformanceScore? {
        guard let root = XMLNode.parse(Data(musicXML.utf8)), root.name == "score-partwise" else { return nil }
        let parts = root.children.filter { $0.name == "part" }
        guard !parts.isEmpty else { return nil }
        let piano = choosePiano(root, parts)
        var written: [WrittenMeasure] = []
        for (k, part) in parts.enumerated() {
            try readPart(part, into: &written, piano: k == piano)
        }
        guard !written.isEmpty else { return nil }
        return try PerformanceScore(
            written: written, twoStaves: staffCount(parts[piano]) == 2, pianoPart: piano,
            partStaves: parts.map(staffCount))
    }

    private init(written: [WrittenMeasure], twoStaves: Bool, pianoPart: Int, partStaves: [Int])
        throws(UnsupportedScore)
    {
        self.twoStaves = twoStaves
        self.pianoPart = pianoPart
        self.partStaves = partStaves
        writtenMeasures = written.count
        let order = try Self.performanceOrder(written)
        var seen: [Int: Int] = [:]
        var measures: [PlayedMeasure] = []
        var changes: [(at: Fraction, bpm: Double)] = []
        var notes: [(quarter: Fraction, play: Int, note: Note)] = []
        var q = Fraction.zero
        for i in order {
            let m = written[i]
            seen[i, default: 0] += 1
            measures.append(
                PlayedMeasure(
                    measure: m.number, occurrence: seen[i]!, quarter: q.double, length: m.length.double, index: i))
            do {
                for tempo in m.tempos.sorted(by: { ($0.offset, $0.bpm) < ($1.offset, $1.bpm) }) {
                    changes.append((try q + tempo.offset, tempo.bpm))
                }
                for note in m.notes {
                    notes.append((try q + note.offset, measures.count - 1, note))
                }
                q = try q + m.length
            } catch {
                throw UnsupportedScore(message: "measure \(m.number): durations cannot be timed exactly")
            }
        }
        let marked = changes.first?.bpm ?? Self.defaultBpm
        var map: [(at: Fraction, bpm: Double)] = [(.zero, marked)]
        for (at, bpm) in changes where bpm != map[map.count - 1].bpm {
            if map[map.count - 1].at == at {
                map[map.count - 1].bpm = bpm
            } else {
                map.append((at, bpm))
            }
        }
        tempo = marked
        tempoMap = map.map { TempoPoint(quarter: $0.at.double, bpm: $0.bpm) }
        self.measures = measures
        self.notes = notes
    }

    /// R8.4: the expected events of `hands` in performance order, with their written positions.
    public func events(_ hands: HandSelection) -> [PerformanceEvent] {
        let selected = notes.filter { hands.staves.contains(twoStaves ? $0.note.staff : 1) }
        var tieEnds: [Fraction: [Note]] = [:]
        for (pq, _, note) in selected where note.tieStop && !note.grace {
            tieEnds[pq, default: []].append(note)
        }
        var byOnset: [Fraction: [(play: Int, note: Note)]] = [:]
        for (pq, play, note) in selected where !note.grace && !note.tieStop {
            if tieEnds[pq]?.contains(where: { note.isHeld(by: $0) }) == true { continue }
            byOnset[pq, default: []].append((play, note))
        }
        let onsets = byOnset.keys.sorted()
        var graces = Array(repeating: Set<UInt8>(), count: onsets.count)
        for (pq, _, note) in selected where note.grace {
            if let target = onsets.firstIndex(where: { $0 >= pq }) {
                graces[target].insert(note.midi)
            }
        }
        return onsets.enumerated().map { k, pq in
            let group = byOnset[pq]!
            let play = group[0].play
            let m = measures[play]
            // Every note in the group starts at the same written offset of its measure.
            let offset = group[0].note.offset
            let event = ExpectedEvent(
                quarter: pq.double,
                timeMs: tempoMap.milliseconds(atQuarter: pq.double),
                measure: m.measure,
                beat: offset.double + 1,
                pitches: group.map(\.note.midi),
                occurrence: m.occurrence,
                graces: Array(graces[k]),
                ornaments: group.filter(\.note.ornament).map(\.note.midi),
                arpeggio: group.contains { $0.note.arpeggio }
            )
            return PerformanceEvent(
                event: event, measureIndex: m.index, offset: offset.double,
                staves: Array(Set(group.map(\.note.staff))).sorted())
        }
    }

    /// The played measure holding `event` (its measure and pass).
    public func playedMeasure(of event: ExpectedEvent) -> PlayedMeasure? {
        measures.first { $0.measure == event.measure && $0.occurrence == event.occurrence }
    }

    // MARK: - Reading (R8.1, R8.2)

    struct Note: Sendable {
        var offset: Fraction
        var staff: Int
        var midi: UInt8
        var grace: Bool
        var tieStop: Bool
        var ornament: Bool
        var arpeggio: Bool
        var voice = "1"
        var tieStart = false
        /// `print-object="no"` or `<notehead>none</notehead>`.
        var hidden = false
        var defaultX: Double? = nil

        /// R8.4 shared tie ends: a note of another voice on `tieEnd`'s staff and pitch that shows no notehead of its own.
        func isHeld(by tieEnd: Note) -> Bool {
            guard tieEnd.staff == staff, tieEnd.midi == midi, tieEnd.voice != voice else { return false }
            if hidden { return true }
            guard let x = defaultX, let other = tieEnd.defaultX else {
                return defaultX == nil && tieEnd.defaultX == nil
            }
            return abs(x - other) <= PerformanceScore.sharedX
        }
    }

    /// Tenths: two `default-x` values this close are one notehead (R8.4).
    static let sharedX = 0.5

    struct WrittenMeasure: Sendable {
        var number: Int
        var length = Fraction.zero
        var forward = false
        /// Times, 0 = not given.
        var backward: Int?
        var endingStart: [Int]?
        var endingStop = false
        var segno: String?
        var coda: String?
        var toCoda: String?
        var daCapo = false
        var dalSegno: String?
        var fine = false
        var tempos: [(offset: Fraction, bpm: Double)] = []
        var notes: [Note] = []

        init(number: Int) { self.number = number }
    }

    private static let steps: [String: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let ornamentNames: Set<String> = [
        "trill-mark", "mordent", "inverted-mordent", "turn", "delayed-turn", "inverted-turn",
        "delayed-inverted-turn", "vertical-turn", "inverted-vertical-turn", "shake", "haydn",
    ]

    /// The most staves the part declares anywhere (a part may switch from one staff to two later).
    static func staffCount(_ part: XMLNode) -> Int {
        part.descendants("staves").compactMap { Int($0.text) }.max() ?? 1
    }

    /// R8.1: the first part with two staves, else the first named or sounding like a piano, else the first.
    private static func choosePiano(_ root: XMLNode, _ parts: [XMLNode]) -> Int {
        if let two = parts.firstIndex(where: { staffCount($0) == 2 }) { return two }
        var names: [String: String] = [:]
        for scorePart in root.descendants("score-part") {
            var label = (scorePart.child("part-name")?.text ?? "").lowercased()
            for sound in scorePart.descendants("instrument-sound") {
                label += " " + sound.text.lowercased()
            }
            names[scorePart.attributes["id"] ?? ""] = label
        }
        return parts.firstIndex { (names[$0.attributes["id"] ?? ""] ?? "").contains("piano") } ?? 0
    }

    /// Adds one part's structure, marks and (for the piano) notes to the shared measure list.
    private static func readPart(_ part: XMLNode, into measures: inout [WrittenMeasure], piano: Bool)
        throws(UnsupportedScore)
    {
        var divisions = Fraction.one
        var number = 0
        for (i, m) in part.children.filter({ $0.name == "measure" }).enumerated() {
            number = m.attributes["number"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? number
            if i == measures.count { measures.append(WrittenMeasure(number: number)) }
            do {
                try readMeasure(m, into: &measures[i], divisions: &divisions, piano: piano)
            } catch let error as UnsupportedScore {
                throw error
            } catch {
                throw UnsupportedScore(
                    message: "measure \(measures[i].number): durations cannot be timed exactly")
            }
        }
    }

    private static func readMeasure(
        _ m: XMLNode, into measure: inout WrittenMeasure, divisions: inout Fraction, piano: Bool
    )
        throws
    {
        var cursor = Fraction.zero
        var lastOnset = Fraction.zero
        var longest = Fraction.zero
        for c in m.children {
            switch c.name {
            case "attributes":
                // A divisions value that cannot be read must not silently keep the previous one.
                if let text = c.child("divisions")?.text {
                    guard let d = try Fraction(text), d > .zero else { throw Fraction.Overflow() }
                    divisions = d
                }
            case "backup":
                cursor = try cursor - duration(c) / divisions
            case "forward":
                cursor = try cursor + duration(c) / divisions
            case "direction", "sound":
                for s in c.name == "sound" ? [c] : c.descendants("sound") {
                    try readSound(s, &measure, cursor)
                }
            case "barline":
                readBarline(c, &measure)
            case "note":
                let grace = c.child("grace") != nil
                let chord = c.child("chord") != nil
                let onset = chord ? lastOnset : cursor
                lastOnset = onset
                if !grace, !chord { cursor = try cursor + duration(c) / divisions }
                if piano, let note = readNote(c, onset, grace) { measure.notes.append(note) }
            default:
                break
            }
            longest = max(longest, cursor)
        }
        measure.length = max(measure.length, longest)
    }

    private static func duration(_ e: XMLNode) throws(Fraction.Overflow) -> Fraction {
        guard let text = e.child("duration")?.text else { return .zero }
        guard let value = try Fraction(text) else { throw Fraction.Overflow() }
        return value
    }

    private static func readNote(_ c: XMLNode, _ onset: Fraction, _ grace: Bool) -> Note? {
        guard let pitch = c.child("pitch"), c.child("cue") == nil else { return nil }
        // A pitch that cannot be read is skipped rather than guessed.
        guard let step = pitch.child("step").flatMap({ steps[$0.text.trimmingCharacters(in: .whitespaces)] }),
            let alter = Double(pitch.child("alter")?.text.trimmingCharacters(in: .whitespaces) ?? "0"),
            let octave = pitch.child("octave").flatMap({ Int($0.text.trimmingCharacters(in: .whitespaces)) })
        else { return nil }
        let alterValue = alter.rounded(.toNearestOrEven)
        // Anything this far out is not a MIDI pitch; checked before converting so nothing overflows.
        guard alterValue.isFinite, abs(alterValue) <= 1000, (-1000...1000).contains(octave) else { return nil }
        let midi = (octave + 1) * 12 + step + Int(alterValue)
        guard (0...127).contains(midi) else { return nil }
        let ornaments = c.descendants("ornaments").flatMap(\.children).map(\.name)
        return Note(
            offset: onset,
            staff: c.child("staff").flatMap { Int($0.text) } ?? 1,
            midi: UInt8(midi),
            grace: grace,
            tieStop: c.children.contains { $0.name == "tie" && $0.attributes["type"] == "stop" },
            ornament: ornaments.contains(where: ornamentNames.contains),
            arpeggio: !c.descendants("arpeggiate").isEmpty,
            voice: c.child("voice").map { $0.text.trimmingCharacters(in: .whitespaces) }.flatMap {
                $0.isEmpty ? nil : $0
            }
                ?? "1",
            tieStart: c.children.contains { $0.name == "tie" && $0.attributes["type"] == "start" },
            hidden: c.attributes["print-object"] == "no"
                || c.child("notehead")?.text.trimmingCharacters(in: .whitespaces) == "none",
            defaultX: c.attributes["default-x"].flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    /// Tempos the app can time and show; anything outside is refused, not clamped.
    public static let tempoRange = 1.0...1000.0

    private static func readSound(_ s: XMLNode, _ m: inout WrittenMeasure, _ cursor: Fraction) throws(UnsupportedScore)
    {
        func mark(_ name: String) -> String? {
            guard let value = s.attributes[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
                value.lowercased() != "no"
            else { return nil }
            return value
        }
        /// Python's `a or b`: keeps a non-empty first mark.
        func or(_ a: String?, _ b: String?) -> String? { a?.isEmpty == false ? a : b }
        if let raw = s.attributes["tempo"], !raw.isEmpty, let bpm = Double(raw.trimmingCharacters(in: .whitespaces)),
            !(bpm <= 0), !m.tempos.contains(where: { $0.offset == cursor })
        {
            guard tempoRange.contains(bpm) else {
                throw UnsupportedScore(message: "measure \(m.number): tempo \(raw) is outside 1–1000 BPM")
            }
            m.tempos.append((cursor, bpm))
        }
        m.segno = or(m.segno, mark("segno"))
        m.coda = or(m.coda, mark("coda"))
        m.toCoda = or(m.toCoda, mark("tocoda"))
        m.dalSegno = or(m.dalSegno, mark("dalsegno"))
        m.daCapo = m.daCapo || mark("dacapo") != nil
        m.fine = m.fine || mark("fine") != nil
    }

    private static func readBarline(_ b: XMLNode, _ m: inout WrittenMeasure) {
        if let rep = b.child("repeat") {
            if rep.attributes["direction"] == "forward" {
                m.forward = true
            } else if rep.attributes["direction"] == "backward", m.backward == nil {
                m.backward = Int(rep.attributes["times"] ?? "0") ?? 0
            }
        }
        if let end = b.child("ending") {
            let kind = end.attributes["type"] ?? ""
            if kind == "start", m.endingStart == nil {
                m.endingStart = (end.attributes["number"] ?? "").replacingOccurrences(of: ",", with: " ")
                    .split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
            } else if kind == "stop" || kind == "discontinue" {
                m.endingStop = true
            }
        }
    }

    // MARK: - Performance order (R8.3)

    private struct Ending {
        var first: Int
        var last: Int
        var numbers: [Int]
        /// Last ending of its group (not directly followed by another ending).
        var final = true
    }

    /// Consecutive ending spans (one volta group).
    private struct Group {
        var first: Int
        var last: Int
        var spans: [Ending]
    }

    private final class Repeat {
        let start: Int
        /// Last measure inside the repeat, including its volta group.
        let extent: Int
        init(_ start: Int, _ extent: Int) {
            self.start = start
            self.extent = extent
        }
    }

    private final class Frame {
        let repeatRef: Repeat
        var passes = 1
        init(_ repeatRef: Repeat) { self.repeatRef = repeatRef }
    }

    private static func endings(_ ms: [WrittenMeasure]) -> [Int: Ending] {
        var spans: [Ending] = []
        var i = 0
        while i < ms.count {
            guard let numbers = ms[i].endingStart else {
                i += 1
                continue
            }
            var j = i
            while j + 1 < ms.count, !ms[j].endingStop, ms[j + 1].endingStart == nil { j += 1 }
            spans.append(Ending(first: i, last: j, numbers: numbers))
            i = j + 1
        }
        for k in spans.indices.dropLast() where spans[k + 1].first == spans[k].last + 1 {
            spans[k].final = false
        }
        var out: [Int: Ending] = [:]
        for span in spans {
            for k in span.first...span.last { out[k] = span }
        }
        return out
    }

    private static func groups(_ ms: [WrittenMeasure], _ ends: [Int: Ending]) -> [Int: Group] {
        var out: [Int: Group] = [:]
        var i = 0
        while i < ms.count {
            guard let first = ends[i] else {
                i += 1
                continue
            }
            var spans = [first]
            while let next = ends[spans[spans.count - 1].last + 1] { spans.append(next) }
            let group = Group(first: spans[0].first, last: spans[spans.count - 1].last, spans: spans)
            for k in group.first...group.last { out[k] = group }
            i = group.last + 1
        }
        return out
    }

    /// Pairs every backward repeat with its start (R8.3): the innermost open forward repeat, else the
    /// measure after the previous top-level repeat (its volta group included), else the first measure.
    /// A backward repeat in a volta group whose repeat is already known repeats that same region.
    private static func repeats(_ ms: [WrittenMeasure], _ vg: [Int: Group]) throws(UnsupportedScore)
        -> (byBack: [Int: Repeat], byGroup: [Int: Repeat])
    {
        var byBack: [Int: Repeat] = [:]
        var byGroup: [Int: Repeat] = [:]
        var forwards: [Int] = []
        var after = 0
        for (i, m) in ms.enumerated() {
            if m.forward { forwards.append(i) }
            guard m.backward != nil else { continue }
            let g = vg[i]
            if let g, let known = byGroup[g.first] {
                byBack[i] = known
                continue
            }
            let start = forwards.popLast() ?? after
            let r: Repeat
            if let g, start < g.first {
                r = Repeat(start, g.last)
                byGroup[g.first] = r
            } else {
                r = Repeat(start, i)
            }
            byBack[i] = r
            if forwards.isEmpty { after = r.extent + 1 }
        }
        for first in Set(vg.values.map(\.first)).sorted() where byGroup[first] == nil {
            throw UnsupportedScore(message: "measure \(ms[first].number): a volta group without a backward repeat")
        }
        return (byBack, byGroup)
    }

    /// How often the repeat ending at backward repeat `i` is played.
    private static func times(_ ms: [WrittenMeasure], _ ends: [Int: Ending], _ i: Int) -> Int {
        if let given = ms[i].backward, given != 0 { return given }
        guard let span = ends[i] else { return 2 }
        return (span.numbers.max() ?? 1) + 1
    }

    /// R8.3: expands nested repeats, voltas and D.C./D.S./Coda into the order the measures are played.
    static func performanceOrder(_ ms: [WrittenMeasure]) throws(UnsupportedScore) -> [Int] {
        let ends = endings(ms)
        let vg = groups(ms, ends)
        let (byBack, byGroup) = try repeats(ms, vg)
        var starts: [Int: [Repeat]] = [:]
        var known: [Repeat] = []
        for key in byBack.keys.sorted() where !known.contains(where: { $0 === byBack[key]! }) {
            known.append(byBack[key]!)
        }
        for r in known { starts[r.start, default: []].append(r) }
        for (key, list) in starts {
            starts[key] = list.enumerated().sorted { ($0.element.extent, $1.offset) > ($1.element.extent, $0.offset) }
                .map(\.element)
        }
        var order: [Int] = []
        var frames: [Frame] = []
        var jumped = false
        var used: Set<String> = []

        func enter(_ j: Int) -> Int {
            frames.removeAll { !($0.repeatRef.start <= j && j <= $0.repeatRef.extent) }
            if !jumped {
                for r in starts[j] ?? [] where !frames.contains(where: { $0.repeatRef === r }) {
                    frames.append(Frame(r))
                }
            }
            return j
        }
        func passes(_ r: Repeat) -> Frame {
            if let f = frames.first(where: { $0.repeatRef === r }) { return f }
            let f = Frame(r)
            frames.append(f)
            return f
        }

        var i = enter(0)
        while i < ms.count {
            if let g = vg[i], g.first == i, !jumped {
                let k = passes(byGroup[i]!).passes
                if !g.spans.contains(where: { $0.numbers.contains(k) }) {
                    throw UnsupportedScore(message: "measure \(ms[i].number): no volta for pass \(k) of its repeat")
                }
            }
            if let span = ends[i], span.first == i {
                let k = jumped ? 0 : passes(byGroup[vg[i]!.first]!).passes
                if !(jumped ? span.final : span.numbers.contains(k)) {
                    i = enter(span.last + 1)
                    continue
                }
            }
            if order.count == maxMeasuresPlayed {
                throw UnsupportedScore(
                    message:
                        "measure \(ms[i].number): the performance order passes \(maxMeasuresPlayed) played measures")
            }
            order.append(i)
            let m = ms[i]
            if m.backward != nil, !jumped {
                let r = byBack[i]!
                let f = passes(r)
                if f.passes < times(ms, ends, i) {
                    f.passes += 1
                    i = enter(r.start)
                    continue
                }
            }
            if m.fine, jumped { break }
            if let toCoda = m.toCoda, jumped {
                i = enter(try findMark(ms, \.coda, "coda", toCoda, m.number))
                continue
            }
            if m.daCapo, !used.contains("dc\(i)") {
                used.insert("dc\(i)")
                jumped = true
                i = enter(0)
                continue
            }
            if let dalSegno = m.dalSegno, !used.contains("ds\(i)") {
                used.insert("ds\(i)")
                jumped = true
                i = enter(try findMark(ms, \.segno, "segno", dalSegno, m.number))
                continue
            }
            i = enter(i + 1)
        }
        return order
    }

    /// The segno/coda a jump goes to: the mark with the same value, else the only such mark.
    private static func findMark(
        _ ms: [WrittenMeasure], _ key: KeyPath<WrittenMeasure, String?>, _ kind: String, _ value: String, _ at: Int
    ) throws(UnsupportedScore) -> Int {
        let marks = ms.indices.compactMap { j in ms[j][keyPath: key].flatMap { $0.isEmpty ? nil : (j, $0) } }
        let exact = marks.filter { $0.1 == value }
        if exact.count == 1 { return exact[0].0 }
        if exact.isEmpty, marks.count == 1 { return marks[0].0 }
        throw UnsupportedScore(
            message: "measure \(at): no unambiguous \(kind) for '\(value)' (\(marks.count) \(kind) marks)")
    }

    // MARK: - Verovio input

    /// Rewrites every `<staves>` of each part to that part's largest count, for the copy Verovio reads:
    /// Verovio cannot follow a part that changes from one staff to two. Parts, measures and notes stay as written.
    public static func staffCountsUpFront(_ musicXML: String) -> String {
        let partOpen = try! NSRegularExpression(pattern: #"<part(\s[^>]*)?>"#)
        let staves = try! NSRegularExpression(pattern: #"(<staves(?:\s[^>]*)?>)\s*(\d+)\s*(</staves>)"#)
        let text = musicXML as NSString
        var result = ""
        var position = 0
        for open in partOpen.matches(in: musicXML, range: NSRange(location: 0, length: text.length)) {
            guard open.range.location >= position else { continue }
            let close = text.range(
                of: "</part>",
                range: NSRange(location: NSMaxRange(open.range), length: text.length - NSMaxRange(open.range)))
            guard close.location != NSNotFound else { break }
            let bodyRange = NSRange(location: open.range.location, length: NSMaxRange(close) - open.range.location)
            let body = text.substring(with: bodyRange)
            let bodyLength = (body as NSString).length
            let counts = staves.matches(in: body, range: NSRange(location: 0, length: bodyLength)).compactMap {
                Int((body as NSString).substring(with: $0.range(at: 2)))
            }
            result += text.substring(with: NSRange(location: position, length: open.range.location - position))
            if let most = counts.max(), counts.contains(where: { $0 != most }) {
                result += staves.stringByReplacingMatches(
                    in: body, range: NSRange(location: 0, length: bodyLength), withTemplate: "$1\(most)$3")
            } else {
                result += body
            }
            position = NSMaxRange(bodyRange)
        }
        result += text.substring(from: position)
        return result
    }
}

// MARK: - Exact quarters

/// An exact rational number of quarters (MusicXML durations divided by divisions).
struct Fraction: Sendable, Hashable, Comparable {
    private(set) var num: Int
    private(set) var den: Int

    static let zero = Fraction(0, 1)
    static let one = Fraction(1, 1)

    /// Raised instead of trapping when exact quarters no longer fit in 64 bits.
    struct Overflow: Error {}

    init(_ num: Int, _ den: Int) {
        // Callers keep both within ±Int.max, so negation cannot overflow.
        let sign = den < 0 ? -1 : 1
        let g = Swift.max(Self.gcd(num.magnitude, den.magnitude), 1)
        self.num = sign * (num / Int(g))
        self.den = sign * (den / Int(g))
    }

    /// Parses an integer, decimal or `a/b` string; `nil` when it is not a number.
    /// - Throws: `Overflow` for a number too large to count exactly.
    init?(_ text: String) throws(Overflow) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let slash = t.firstIndex(of: "/") {
            let (a, b) = (t[..<slash], t[t.index(after: slash)...])
            guard Self.isInteger(a), Self.isInteger(b) else { return nil }
            guard let n = Int(a), let d = Int(b), n != .min, d != .min else { throw Overflow() }
            guard d != 0 else { return nil }
            self.init(n, d)
            return
        }
        let negative = t.hasPrefix("-")
        let digits = negative || t.hasPrefix("+") ? String(t.dropFirst()) : t
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            !(parts.count == 1 && parts[0].isEmpty), parts.contains(where: { !$0.isEmpty })
        else { return nil }
        // Trailing zeros add no value; every remaining decimal place is kept exactly or overflows.
        let fraction = parts.count == 2 ? String(parts[1].reversed().drop { $0 == "0" }.reversed()) : ""
        var den = 1
        for _ in 0..<fraction.count { den = try Self.multiply(den, 10) }
        guard let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])),
            let frac = Int(fraction.isEmpty ? "0" : fraction)
        else { throw Overflow() }
        let num = try Self.add(try Self.multiply(whole, den), frac)
        self.init(negative ? -num : num, den)
    }

    private static func isInteger(_ text: Substring) -> Bool {
        let digits = text.hasPrefix("-") || text.hasPrefix("+") ? text.dropFirst() : text
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    var double: Double { Double(num) / Double(den) }

    static func + (a: Fraction, b: Fraction) throws(Overflow) -> Fraction {
        let l = try multiply(a.den / Int(gcd(a.den.magnitude, b.den.magnitude)), b.den)
        return Fraction(try add(try multiply(a.num, l / a.den), try multiply(b.num, l / b.den)), l)
    }
    static func - (a: Fraction, b: Fraction) throws(Overflow) -> Fraction { try a + Fraction(-b.num, b.den) }
    static func / (a: Fraction, b: Fraction) throws(Overflow) -> Fraction {
        guard b.num != 0 else { throw Overflow() }
        let g1 = Int(Swift.max(gcd(a.num.magnitude, b.num.magnitude), 1))
        let g2 = Int(gcd(a.den.magnitude, b.den.magnitude))
        return Fraction(try multiply(a.num / g1, b.den / g2), try multiply(a.den / g2, b.num / g1))
    }
    /// Exact in 128 bits, so comparing never overflows.
    static func < (a: Fraction, b: Fraction) -> Bool {
        let left = a.num.multipliedFullWidth(by: b.den)
        let right = b.num.multipliedFullWidth(by: a.den)
        return (left.high, left.low) < (right.high, right.low)
    }

    /// Checked within ±Int.max (never `Int.min`, so signs can always flip).
    private static func multiply(_ a: Int, _ b: Int) throws(Overflow) -> Int {
        let (r, o) = a.multipliedReportingOverflow(by: b)
        guard !o, r != .min else { throw Overflow() }
        return r
    }
    private static func add(_ a: Int, _ b: Int) throws(Overflow) -> Int {
        let (r, o) = a.addingReportingOverflow(b)
        guard !o, r != .min else { throw Overflow() }
        return r
    }

    private static func gcd(_ a: UInt, _ b: UInt) -> UInt { b == 0 ? a : gcd(b, a % b) }
}

// MARK: - A small XML tree

/// An element with its local name (any prefix dropped), attributes, direct text and child elements.
final class XMLNode: @unchecked Sendable {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [XMLNode] = []
    fileprivate var rawText = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    var text: String { rawText.trimmingCharacters(in: .whitespacesAndNewlines) }

    func child(_ name: String) -> XMLNode? { children.first { $0.name == name } }

    /// This element and everything below it named `name`, in document order.
    func descendants(_ name: String) -> [XMLNode] {
        var out: [XMLNode] = []
        func walk(_ node: XMLNode) {
            if node.name == name { out.append(node) }
            node.children.forEach(walk)
        }
        walk(self)
        return out
    }

    static func parse(_ data: Data) -> XMLNode? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldResolveExternalEntities = false
        return parser.parse() ? builder.root : nil
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XMLNode?
        private var stack: [XMLNode] = []

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            let local = name.split(separator: ":").last.map(String.init) ?? name
            let node = XMLNode(name: local, attributes: attributes)
            if let parent = stack.last { parent.children.append(node) } else { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.rawText += string
        }
    }
}
