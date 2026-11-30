import Foundation

/// A text in both languages; `pinyin` (toneless, syllables split by spaces) is for search only.
public struct Bilingual: Sendable, Hashable, Codable {
    public var zh: String
    public var en: String
    public var pinyin: String?

    public init(zh: String, en: String, pinyin: String? = nil) {
        self.zh = zh
        self.en = en
        self.pinyin = pinyin
    }

    public func inLanguage(chinese: Bool) -> String { chinese ? zh : en }
    public func other(chinese: Bool) -> String { chinese ? en : zh }
}

/// A library level (D12): 1 启蒙 Starter … 6 高级 Advanced.
public struct LibraryLevel: Sendable, Hashable, Decodable {
    public var level: Int
    public var name: Bilingual
    public var description: Bilingual
}

/// One tag facet (period, type, origin or skill) with its values in catalog order.
public struct TagFacet: Sendable, Hashable {
    public struct Value: Sendable, Hashable {
        public var id: String
        public var label: Bilingual
    }

    public var id: String
    public var label: Bilingual
    public var values: [Value]
}

/// Derived from the duration, never stored (D12): short < 1 min, medium 1–3 min, long > 3 min.
public enum PieceLength: String, CaseIterable, Sendable, Hashable {
    case short, medium, long

    public static func of(seconds: Double) -> PieceLength {
        seconds < 60 ? .short : seconds <= 180 ? .medium : .long
    }

    public var label: Bilingual {
        switch self {
        case .short: Bilingual(zh: "短", en: "Short")
        case .medium: Bilingual(zh: "中", en: "Medium")
        case .long: Bilingual(zh: "长", en: "Long")
        }
    }
}

/// One catalog piece (D12). `file` is relative to `fixtures/`.
public struct LibraryPiece: Sendable, Hashable, Decodable {
    public struct Licence: Sendable, Hashable, Decodable {
        public var name: String
        public var url: String?
    }

    public var id: String
    public var title: Bilingual
    public var composer: Bilingual
    public var level: Int?
    public var tags: [String]
    public var key: String?
    public var metre: String?
    public var durationSeconds: Double?
    public var source: String
    public var file: String?
    public var licence: Licence?
    public var attribution: String?

    public init(
        id: String, title: Bilingual, composer: Bilingual, level: Int?, tags: [String] = [], key: String? = nil,
        metre: String? = nil, durationSeconds: Double? = nil, source: String = "bundled", file: String? = nil,
        licence: Licence? = nil, attribution: String? = nil
    ) {
        self.id = id
        self.title = title
        self.composer = composer
        self.level = level
        self.tags = tags
        self.key = key
        self.metre = metre
        self.durationSeconds = durationSeconds
        self.source = source
        self.file = file
        self.licence = licence
        self.attribution = attribution
    }

    public var length: PieceLength? { durationSeconds.map(PieceLength.of) }

    /// "1:05" from the duration.
    public var lengthText: String? {
        durationSeconds.map {
            let s = Int($0.rounded())
            return "\(s / 60):" + String(format: "%02d", s % 60)
        }
    }
}

public enum LibrarySort: String, CaseIterable, Sendable {
    case level, title, recent
}

/// What the library shows (docs/ux.md "Library"): one level or all (`level` nil; `unrated` for the
/// "未分级 Unrated" shelf), tags OR within a facet and AND across facets, lengths OR, and a search.
public struct LibraryFilter: Sendable, Hashable {
    public var level: Int?
    public var unrated = false
    public var tags: Set<String> = []
    public var lengths: Set<PieceLength> = []
    public var query = ""
    public var sort = LibrarySort.level

    public init(
        level: Int? = nil, unrated: Bool = false, tags: Set<String> = [], lengths: Set<PieceLength> = [],
        query: String = "", sort: LibrarySort = .level
    ) {
        self.level = level
        self.unrated = unrated
        self.tags = tags
        self.lengths = lengths
        self.query = query
        self.sort = sort
    }

    public var isActive: Bool {
        level != nil || unrated || !tags.isEmpty || !lengths.isEmpty
            || !query.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// The song library catalog, `fixtures/library/catalog.json` (D12).
public struct LibraryCatalog: Sendable {
    public static let unrated = Bilingual(zh: "未分级", en: "Unrated")

    public var levels: [LibraryLevel]
    public var facets: [TagFacet]
    public var pieces: [LibraryPiece]

    public init(levels: [LibraryLevel], facets: [TagFacet], pieces: [LibraryPiece]) {
        self.levels = levels
        self.facets = facets
        self.pieces = pieces
    }

    /// Reads `catalog.json`. Facets and their values keep the file's order.
    public static func parse(_ data: Data) throws -> LibraryCatalog {
        struct Facet: Decodable {
            var label: Bilingual
            var values: [String: Bilingual]
        }
        struct File: Decodable {
            var levels: [LibraryLevel]
            var tags: [String: Facet]
            var pieces: [LibraryPiece]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        // JSON objects decode unordered; the vocabulary comes before the pieces, so a key's first quoted
        // occurrence gives its place in the file.
        let text = String(decoding: data, as: UTF8.self)
        func position(_ key: String) -> Int {
            text.range(of: "\"\(key)\"").map { text.distance(from: text.startIndex, to: $0.lowerBound) } ?? .max
        }
        let facets = file.tags.map { id, facet in
            TagFacet(
                id: id, label: facet.label,
                values: facet.values.map { TagFacet.Value(id: $0.key, label: $0.value) }
                    .sorted { (position($0.id), $0.id) < (position($1.id), $1.id) })
        }
        .sorted { (position($0.id), $0.id) < (position($1.id), $1.id) }
        return LibraryCatalog(levels: file.levels.sorted { $0.level < $1.level }, facets: facets, pieces: file.pieces)
    }

    public func level(_ n: Int?) -> LibraryLevel? { levels.first { $0.level == n } }

    /// The facet a tag belongs to, or nil for a tag outside the vocabulary.
    public func facet(of tag: String) -> TagFacet? { facets.first { $0.values.contains { $0.id == tag } } }

    /// The `items` that pass `filter`, sorted (stably). `piece` gives an item's catalog record (nil for an
    /// imported score with none: it has no level, tags or length); `title` its shown title, for sorting and
    /// for searching an item without a record; `lastPractisedMs` when it was last practised.
    public func select<T>(
        _ items: [T], filter: LibraryFilter, piece: (T) -> LibraryPiece?, title: (T) -> String,
        lastPractisedMs: (T) -> Int64? = { _ in nil }
    ) -> [T] {
        let byFacet = Dictionary(grouping: filter.tags) { facet(of: $0)?.id ?? "" }
        let kept = items.enumerated().filter { _, item in
            let p = piece(item)
            guard filter.level == nil || p?.level == filter.level, !filter.unrated || p?.level == nil else {
                return false
            }
            guard byFacet.values.allSatisfy({ tags in p.map { p in tags.contains { p.tags.contains($0) } } ?? false })
            else { return false }
            guard filter.lengths.isEmpty || p?.length.map(filter.lengths.contains) == true else { return false }
            return p.map { LibrarySearch.matches(filter.query, piece: $0) }
                ?? LibrarySearch.matches(filter.query, text: title(item))
        }
        let sorted: [(offset: Int, element: T)]
        switch filter.sort {
        case .level:
            sorted = kept.sorted {
                (piece($0.element)?.level ?? .max, $0.offset) < (piece($1.element)?.level ?? .max, $1.offset)
            }
        case .title:
            sorted = kept.sorted {
                let (a, b) = (LibrarySearch.fold(title($0.element)), LibrarySearch.fold(title($1.element)))
                return a != b ? a < b : $0.offset < $1.offset
            }
        case .recent:
            sorted = kept.sorted {
                let (a, b) = (lastPractisedMs($0.element) ?? .min, lastPractisedMs($1.element) ?? .min)
                return a != b ? a > b : $0.offset < $1.offset
            }
        }
        return sorted.map(\.element)
    }

    /// Kid shelves (docs/ux.md): one per level from 1 upwards that has pieces, then "未分级 Unrated" (level
    /// nil) for pieces without a level. Items keep their order within a shelf. Levels in `hidden` (a
    /// parent's choice) are left out; Unrated is always shown.
    public static func shelves<T>(
        _ items: [T], hiding hidden: [Int] = [], level: (T) -> Int?
    ) -> [(level: Int?, items: [T])] {
        let grouped = Dictionary(grouping: items.filter { level($0).map { !hidden.contains($0) } ?? true }, by: level)
        let numbered = grouped.keys.compactMap { $0 }.sorted().map { (level: Optional($0), items: grouped[$0]!) }
        return numbered + (grouped[nil].map { [(level: nil, items: $0)] } ?? [])
    }

    /// The shelf the kid home opens at: the highest level with a starred piece, else the lowest level.
    public static func startShelf(levels: [Int?], starred: [Int?]) -> Int? {
        starred.compactMap { $0 }.max() ?? levels.compactMap { $0 }.min()
    }
}

/// Library search (docs/ux.md): one box matches the Chinese and English titles, the composer and the
/// pinyin, either as whole syllables or as their initials ("mlh" finds 茉莉花), ignoring case, spaces and
/// accents.
public enum LibrarySearch {
    public static func matches(_ query: String, piece: LibraryPiece) -> Bool {
        let q = fold(query)
        if q.isEmpty { return true }
        let texts = [piece.title, piece.composer].flatMap { [$0.zh, $0.en, $0.pinyin].compactMap { $0 } }
        if texts.contains(where: { fold($0).contains(q) }) { return true }
        return [piece.title.pinyin, piece.composer.pinyin].compactMap { $0 }.contains { initials($0).contains(q) }
    }

    /// For a score with no catalog record: its title only.
    public static func matches(_ query: String, text: String) -> Bool {
        let q = fold(query)
        return q.isEmpty || fold(text).contains(q)
    }

    /// Lower case, without accents, spaces or punctuation.
    public static func fold(_ s: String) -> String {
        String(
            s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
                .lowercased()
                .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func initials(_ pinyin: String) -> String {
        pinyin.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "'" })
            .compactMap { fold(String($0)).first }
            .map(String.init).joined()
    }
}
