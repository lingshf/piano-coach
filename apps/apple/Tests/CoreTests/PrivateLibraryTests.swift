import Foundation
import ScoreCore
import Testing

/// Pieces from a local checkout of the private lingshf/scores repo (docs/ux.md Library), read in place.
@Suite("Private scores")
struct PrivateLibraryTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "pc-private-\(UUID().uuidString)")
    private let shared: LibraryCatalog

    init() throws {
        shared = try LibraryCatalog.parse(Fixtures.data("library/catalog.json"))
    }

    private static func entry(_ id: String, file: String, source: String = "private") -> [String: Any] {
        [
            "id": id,
            "title": ["zh": "天空之城", "en": "Castle in the Sky", "pinyin": "tian kong zhi cheng"],
            "composer": ["zh": "久石让", "en": "Joe Hisaishi", "pinyin": "jiu shi rang"],
            "level": 3, "tags": ["modern", "japan"], "key": "A minor", "metre": "4/4", "tempo": 80, "measures": 4,
            "durationSeconds": 12, "source": source, "file": file,
            "licence": ["name": "All rights reserved (personal copy)", "url": ""],
            "attribution": "Joe Hisaishi, Castle in the Sky · personal copy",
        ]
    }

    /// Writes a checkout with the shared levels and tags, `pieces`, and one score file.
    private func write(_ pieces: [[String: Any]], edit: (inout [String: Any]) -> Void = { _ in }) throws {
        var catalog = try Fixtures.json("library/catalog.json") as! [String: Any]
        catalog["pieces"] = pieces
        edit(&catalog)
        let scores = root.appending(path: "scores")
        try FileManager.default.createDirectory(at: scores, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: catalog).write(to: root.appending(path: PrivateLibrary.catalogFile))
        try Fixtures.data("scores/twinkle.musicxml").write(to: scores.appending(path: "castle-in-the-sky.musicxml"))
    }

    private func remove() { try? FileManager.default.removeItem(at: root) }

    @Test func privatePiecesWithAFileJoinTheLibraryReadInPlace() throws {
        defer { remove() }
        try write([
            Self.entry("castle-in-the-sky", file: "scores/castle-in-the-sky.musicxml"),
            Self.entry("not-copied-yet", file: "scores/not-copied-yet.musicxml"),
        ])

        let pieces = try PrivateLibrary.load(root: root, shared: shared)

        let piece = try #require(pieces.count == 1 ? pieces.first : nil, "\(pieces)")
        #expect(piece.id == "private:castle-in-the-sky")
        #expect(
            piece.url.standardizedFileURL.path
                == root.appending(path: "scores/castle-in-the-sky.musicxml").standardizedFileURL.path)
        #expect(FileManager.default.contents(atPath: piece.url.path) == (try Fixtures.data("scores/twinkle.musicxml")))
        #expect(LibrarySearch.matches("tkzc", piece: piece.piece))
        #expect(
            shared.select([piece.piece], filter: LibraryFilter(level: 3), piece: { $0 }, title: \.title.en).count == 1)
    }

    @Test(arguments: [
        ("castle-in-the-sky", "scores/castle-in-the-sky.musicxml", "bundled"),
        ("jasmine-flower", "scores/castle-in-the-sky.musicxml", "private"),
        ("c-major-scale", "scores/castle-in-the-sky.musicxml", "private"),
        ("castle-in-the-sky", "../outside.musicxml", "private"),
        ("castle-in-the-sky", "scores/../../outside.musicxml", "private"),
    ])
    func aPieceThatIsNotPrivateReusesAnIdOrLeavesTheCheckoutIsRefused(id: String, file: String, source: String) throws {
        defer { remove() }
        try write([Self.entry(id, file: file, source: source)])

        #expect(throws: PrivateLibraryError.piece(id)) {
            try PrivateLibrary.load(root: root, shared: shared, builtInIds: ["c-major-scale"])
        }
    }

    @Test func aCatalogWithOtherTagsOrLevelsIsRefused() throws {
        defer { remove() }
        try write([]) { catalog in
            var tags = catalog["tags"] as! [String: Any]
            var skill = tags["skill"] as! [String: Any]
            var values = skill["values"] as! [String: Any]
            values.removeValue(forKey: "pedal")
            skill["values"] = values
            tags["skill"] = skill
            catalog["tags"] = tags
        }
        #expect(throws: PrivateLibraryError.vocabulary) { try PrivateLibrary.load(root: root, shared: shared) }

        try write([]) { catalog in
            catalog["levels"] = Array((catalog["levels"] as! [Any]).dropLast())
        }
        #expect(throws: PrivateLibraryError.vocabulary) { try PrivateLibrary.load(root: root, shared: shared) }
    }

    @Test func aFolderWithoutACatalogIsRefused() throws {
        defer { remove() }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(throws: PrivateLibraryError.self) { try PrivateLibrary.load(root: root, shared: shared) }
    }
}
