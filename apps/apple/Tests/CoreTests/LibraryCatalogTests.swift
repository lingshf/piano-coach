import Foundation
import ScoreCore
import Testing

@testable import Practice

/// Every bundled piece in fixtures/library/catalog.json (D12) loads and matches its catalog entry.
@Suite("D12 library catalog")
struct LibraryCatalogTests {
    private static func catalog() throws -> [String: Any] {
        try Fixtures.json("library/catalog.json") as! [String: Any]
    }

    @Test func catalogHasSixLevelsAndBilingualTitles() throws {
        let catalog = try Self.catalog()
        #expect((catalog["levels"] as! [[String: Any]]).map { $0["level"] as! Int } == [1, 2, 3, 4, 5, 6])
        for piece in catalog["pieces"] as! [[String: Any]] {
            let title = piece["title"] as! [String: Any]
            #expect(!(title["zh"] as! String).isEmpty)
            #expect(!(title["en"] as! String).isEmpty)
        }
    }

    @Test func everyBundledPieceLoadsAndMatchesItsCatalogEntry() throws {
        let bundled = (try Self.catalog()["pieces"] as! [[String: Any]]).filter { $0["source"] as! String == "bundled" }
        #expect(bundled.count >= 30)
        for piece in bundled {
            let id = piece["id"] as! String
            let xml = String(decoding: try Fixtures.data(piece["file"] as! String), as: UTF8.self)
            let score = try #require(try PerformanceScore.parse(xml), "\(id)")
            #expect(score.measures.count == piece["measures"] as! Int, "\(id)")
            #expect(score.tempo == (piece["tempo"] as! NSNumber).doubleValue, "\(id)")
            #expect(!score.events(.both).isEmpty, "\(id)")
        }
    }

    private static func parsed() throws -> LibraryCatalog {
        try LibraryCatalog.parse(Fixtures.data("library/catalog.json"))
    }

    private static func ids(_ filter: LibraryFilter) throws -> [String] {
        let catalog = try parsed()
        return catalog.select(catalog.pieces, filter: filter, piece: { $0 }, title: \.title.en).map(\.id)
    }

    @Test func parsesLevelsFacetsAndPiecesInFileOrder() throws {
        let catalog = try Self.parsed()
        #expect(catalog.levels.map(\.level) == [1, 2, 3, 4, 5, 6])
        #expect(catalog.facets.map(\.id) == ["period", "type", "origin", "skill"])
        #expect(catalog.facets[0].values.map(\.id) == ["baroque", "classical", "romantic", "modern", "traditional"])
        #expect(catalog.pieces.count == 43)
        #expect(catalog.pieces.allSatisfy { $0.tags.allSatisfy { catalog.facet(of: $0) != nil } })
        #expect(catalog.facet(of: "nope") == nil)
    }

    @Test func filtersAreOrWithinAFacetAndAndAcrossFacets() throws {
        #expect(
            try Self.ids(LibraryFilter(level: 1)) == [
                "twinkle", "ode-to-joy", "two-tigers", "mary-had-a-little-lamb", "london-bridge", "lightly-row",
                "happy-new-year",
            ])
        #expect(
            try Self.ids(LibraryFilter(tags: ["china", "japan"])) == [
                "two-tigers", "happy-new-year", "farewell", "jasmine-flower", "kangding-love-song", "sakura",
            ])
        #expect(
            try Self.ids(LibraryFilter(tags: ["china", "japan", "folk"])) == [
                "two-tigers", "farewell", "jasmine-flower", "kangding-love-song", "sakura",
            ])
        #expect(try Self.ids(LibraryFilter(level: 2, lengths: [.medium, .long])).isEmpty)
        #expect(try Self.ids(LibraryFilter(lengths: [.long])).count == 8)
        #expect(try Self.ids(LibraryFilter(unrated: true)).isEmpty)
        #expect(PieceLength.of(seconds: 59.9) == .short && PieceLength.of(seconds: 60) == .medium)
        #expect(PieceLength.of(seconds: 180) == .medium && PieceLength.of(seconds: 181) == .long)
    }

    @Test func searchMatchesBothTitlesComposerAndPinyin() throws {
        for query in ["mlh", "茉莉", "JASMINE flower", "mo li hua", "molihua"] {
            #expect(try Self.ids(LibraryFilter(query: query)) == ["jasmine-flower"], "\(query)")
        }
        #expect(try Self.ids(LibraryFilter(level: 2, query: "bei duo fen")) == ["fur-elise-easy"])
        #expect(try Self.ids(LibraryFilter(query: "  ")).count == 43)
        #expect(try Self.ids(LibraryFilter(query: "zzzz")).isEmpty)
    }

    @Test func importedScoresAreUnratedAndSortWithTheRest() throws {
        let catalog = try Self.parsed()
        struct Item: Equatable {
            var piece: LibraryPiece?
            var title: String
            var practised: Int64?
        }
        let mine = Item(piece: nil, title: "Étude for Mia", practised: 5)
        let twinkle = Item(piece: catalog.pieces[0], title: "Twinkle", practised: 9)
        let moonlight = Item(piece: catalog.pieces.last, title: "Moonlight", practised: nil)
        let items = [mine, moonlight, twinkle]
        func select(_ filter: LibraryFilter) -> [String] {
            catalog.select(items, filter: filter, piece: \.piece, title: \.title, lastPractisedMs: \.practised)
                .map(\.title)
        }
        #expect(select(LibraryFilter()) == ["Twinkle", "Moonlight", "Étude for Mia"])
        #expect(select(LibraryFilter(unrated: true)) == ["Étude for Mia"])
        #expect(select(LibraryFilter(sort: .title)) == ["Étude for Mia", "Moonlight", "Twinkle"])
        #expect(select(LibraryFilter(sort: .recent)) == ["Twinkle", "Étude for Mia", "Moonlight"])
        #expect(select(LibraryFilter(query: "etude")) == ["Étude for Mia"])
        #expect(select(LibraryFilter(lengths: [.short])) == ["Twinkle"])

        let shelves = LibraryCatalog.shelves(items) { $0.piece?.level }
        #expect(shelves.map(\.level) == [1, 6, nil])
        #expect(shelves.last?.items == [mine])
        #expect(LibraryCatalog.startShelf(levels: [1, 6, nil], starred: []) == 1)
        #expect(LibraryCatalog.startShelf(levels: [1, 6, nil], starred: [1, nil, 6]) == 6)
    }
}
