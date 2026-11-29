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
}
