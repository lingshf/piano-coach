import Testing

@testable import Practice

/// The report's best-ever note (docs/ux.md "Report"): this practice's stars against the profile's earlier best.
@Suite("Report best-ever note")
struct ReportBestTests {
    /// A wait session of `score` with three stars (23 of 24 right first time).
    static func entry(_ id: String, score: String) -> HistoryEntry {
        PracticeHistoryTests.entry(id, score: score, at: 1)
    }

    @Test func aFirstPracticeIsFirstAndANewBestWhenItHasStars() {
        let best = ReportBest(stars: 2, earlier: [Self.entry("a", score: "other")], scoreId: "twinkle")
        #expect(best.kind == .first)
        #expect(best.previousBest == 0 && best.best == 2 && best.isNewBest)
        #expect(!ReportBest(stars: 0, earlier: [], scoreId: "twinkle").isNewBest)
    }

    @Test func comparesWithTheBestOfTheSamePieceOnly() {
        let earlier = [Self.entry("a", score: "twinkle"), Self.entry("b", score: "other")]
        #expect(Stars.of(earlier[0]) == 3)
        let matched = ReportBest(stars: 3, earlier: earlier, scoreId: "twinkle")
        #expect(matched.kind == .matched && !matched.isNewBest && matched.best == 3)
        let below = ReportBest(stars: 1, earlier: earlier, scoreId: "twinkle")
        #expect(below.kind == .below && below.previousBest == 3 && below.best == 3)
    }

    @Test func moreStarsThanBeforeIsANewBest() {
        let best = ReportBest(stars: 3, previousBest: 1, practisedBefore: true)
        #expect(best.kind == .newBest && best.isNewBest && best.best == 3)
        let zero = ReportBest(stars: 1, previousBest: 0, practisedBefore: true)
        #expect(zero.kind == .newBest)
    }
}
