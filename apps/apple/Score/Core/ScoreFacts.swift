import Foundation
import Practice

/// The library details of a MusicXML score, worked out the way fixtures/tools/validate_library.py checks the
/// catalog: the opening tempo, the measures and the seconds in performance order under the tempo map, the first
/// key and time signature, and the title and composer the file names (to prefill an import).
public struct ScoreFacts: Sendable, Equatable {
    public var title = ""
    public var composer = ""
    /// "D minor"; empty if the file has no key signature.
    public var key = ""
    /// "3/4"; "4/4" if the file has no time signature.
    public var metre = "4/4"
    public var tempo = 0.0
    public var measures = 0
    /// 0 if the score could not be read in performance order.
    public var durationSeconds = 0

    public init(
        title: String = "", composer: String = "", key: String = "", metre: String = "4/4", tempo: Double = 0,
        measures: Int = 0, durationSeconds: Int = 0
    ) {
        self.title = title
        self.composer = composer
        self.key = key
        self.metre = metre
        self.tempo = tempo
        self.measures = measures
        self.durationSeconds = durationSeconds
    }

    private static let majorKeys = ["Cb", "Gb", "Db", "Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#"]
    private static let minorKeys = ["Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#", "G#", "D#", "A#"]

    /// The facts of `musicXML`; all empty for text that is not well-formed XML.
    public static func read(musicXML: String) -> ScoreFacts {
        guard let root = XMLNode.parse(Data(musicXML.utf8)) else {
            return ScoreFacts(metre: "")
        }
        var facts = ScoreFacts()
        facts.title = root.child("work")?.child("work-title")?.text ?? ""
        if facts.title.isEmpty {
            facts.title = root.child("movement-title")?.text ?? ""
        }
        facts.composer =
            root.child("identification")?.children.first {
                $0.name == "creator" && $0.attributes["type"] == "composer"
            }?
            .text ?? ""
        if let key = root.descendants("key").first, let fifths = key.child("fifths").flatMap({ Int($0.text) }),
            (-7...7).contains(fifths)
        {
            facts.key =
                key.child("mode")?.text == "minor"
                ? "\(minorKeys[fifths + 7]) minor" : "\(majorKeys[fifths + 7]) major"
        }
        if let time = root.descendants("time").first, let beats = time.child("beats")?.text, !beats.isEmpty,
            let type = time.child("beat-type")?.text, !type.isEmpty
        {
            facts.metre = "\(beats)/\(type)"
        }
        guard let score = try? PerformanceScore.parse(musicXML), let last = score.measures.last else {
            return facts
        }
        facts.tempo = score.tempo
        facts.measures = score.measures.count
        facts.durationSeconds = Int(
            (score.tempoMap.milliseconds(atQuarter: last.quarter + last.length) / 1000).rounded())
        return facts
    }

    /// "G major · 3/4 · ♩=120 · 32 measures · 1:04", for the Add score form.
    public var summary: String {
        var parts = [key, metre].filter { !$0.isEmpty }
        if tempo > 0 {
            parts.append("♩=\(Int(tempo.rounded()))")
        }
        if measures > 0 {
            parts.append("\(measures) measures")
            parts.append("\(durationSeconds / 60):" + String(format: "%02d", durationSeconds % 60))
        }
        return parts.joined(separator: " · ")
    }
}

/// The library details given on import, kept next to the score as `<name>.meta.json` in the catalog's own
/// shape (both titles, composer, level 1…6 or null for 未分级 Unrated, tag slugs, source "imported") so it can be
/// merged into the catalog. Same file as the Windows app writes.
public struct ScoreMeta: Sendable, Equatable, Codable {
    public static let suffix = ".meta.json"

    public var schemaVersion = 1
    public var title: Bilingual
    /// nil in a sidecar written without one; the file's composer is used.
    public var composer: Bilingual?
    public var level: Int?
    public var tags: [String]
    public var source = "imported"
    /// "musicxml" for a MusicXML import, "omr" for a recognised one.
    public var origin = "musicxml"

    public init(title: Bilingual, composer: Bilingual? = nil, level: Int? = nil, tags: [String] = []) {
        self.title = title
        self.composer = composer
        self.level = level
        self.tags = tags
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        title = try c.decodeIfPresent(Bilingual.self, forKey: .title) ?? Bilingual(zh: "", en: "")
        composer = try c.decodeIfPresent(Bilingual.self, forKey: .composer)
        level = try c.decodeIfPresent(Int.self, forKey: .level).flatMap { (1...6).contains($0) ? $0 : nil }
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "imported"
        origin = try c.decodeIfPresent(String.self, forKey: .origin) ?? "musicxml"
    }

    /// The sidecar's name for the score `scoreName` ("Minuet.musicxml" → "Minuet.meta.json").
    public static func name(for scoreName: String) -> String {
        (scoreName as NSString).deletingPathExtension + suffix
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) -> ScoreMeta? { try? JSONDecoder().decode(ScoreMeta.self, from: data) }

    /// Catalog tag slugs (a-z, 0-9, single hyphens) from comma-separated text: "Folk, Hands together" gives folk
    /// and hands-together. Other characters separate words; a tag with none (儿歌) is dropped.
    public static func parseTags(_ text: String) -> [String] {
        var tags: [String] = []
        for raw in text.split(whereSeparator: { ",;，、；".contains($0) }) {
            let words = String(raw.lowercased().map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : " " })
                .split(separator: " ")
            let slug = words.joined(separator: "-")
            if !slug.isEmpty, !tags.contains(slug) {
                tags.append(slug)
            }
        }
        return tags
    }

    /// A title or composer from the file, put in the Chinese half if it has Chinese characters, else the English
    /// one; "小星星 / Twinkle" fills both.
    public static func prefill(_ text: String) -> Bilingual {
        let halves = text.split(separator: "/", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if halves.count == 2, hasChinese(halves[0]), !hasChinese(halves[1]) {
            return Bilingual(zh: halves[0], en: halves[1])
        }
        let text = text.trimmingCharacters(in: .whitespaces)
        return hasChinese(text) ? Bilingual(zh: text, en: "") : Bilingual(zh: "", en: text)
    }

    static func hasChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    /// The library record of an imported score: these details (or, for an older import without a sidecar, none)
    /// with the key, metre and length read from the file. An empty half of a title or composer shows the other.
    public static func piece(id: String, meta: ScoreMeta?, facts: ScoreFacts?, fileName: String) -> LibraryPiece {
        func both(_ b: Bilingual) -> Bilingual {
            Bilingual(zh: b.zh.isEmpty ? b.en : b.zh, en: b.en.isEmpty ? b.zh : b.en, pinyin: b.pinyin)
        }
        var title = both(meta?.title ?? prefill(facts?.title ?? ""))
        if title.zh.isEmpty {
            title = Bilingual(zh: fileName, en: fileName)
        }
        return LibraryPiece(
            id: id, title: title, composer: both(meta?.composer ?? prefill(facts?.composer ?? "")),
            level: meta?.level, tags: meta?.tags ?? [], key: facts.flatMap { $0.key.isEmpty ? nil : $0.key },
            metre: facts.flatMap { $0.metre.isEmpty ? nil : $0.metre },
            durationSeconds: facts.flatMap { $0.durationSeconds > 0 ? Double($0.durationSeconds) : nil },
            source: "imported")
    }
}
