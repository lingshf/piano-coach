import Foundation
import Testing

@testable import Practice

@Suite("Home summary")
struct HomeSummaryTests {
    @Test func recentPiecesAreNewestFirstAndEachOnce() {
        let entries = [
            PracticeHistoryTests.entry("a", score: "twinkle", at: 10),
            PracticeHistoryTests.entry("b", score: "ode", at: 30),
            PracticeHistoryTests.entry("c", score: "twinkle", at: 40),
            PracticeHistoryTests.entry("d", score: "scale", at: 20),
        ]
        #expect(HomeSummary.recentScoreIds(entries, limit: 5) == ["twinkle", "ode", "scale"])
        #expect(HomeSummary.recentScoreIds(entries, limit: 2) == ["twinkle", "ode"])
        #expect(HomeSummary.recentScoreIds(entries, limit: 0).isEmpty)
        #expect(HomeSummary.recentScoreIds([], limit: 3).isEmpty)
    }

    @Test func theLastPieceSkipsPiecesNoLongerInTheLibrary() {
        let entries = [
            PracticeHistoryTests.entry("a", score: "imported/gone.musicxml", at: 50),
            PracticeHistoryTests.entry("b", score: "twinkle", at: 40),
            PracticeHistoryTests.entry("c", score: "imported/gone.musicxml", at: 30),
            PracticeHistoryTests.entry("d", score: "ode", at: 20),
        ]
        let ids = HomeSummary.recentScoreIds(entries, limit: 3) { !$0.hasPrefix("imported/") }
        #expect(ids == ["twinkle", "ode"])
    }

    @Test func durationsKeepTheHour() {
        #expect(ClockText.of(seconds: 0) == "0:00")
        #expect(ClockText.of(seconds: 65) == "1:05")
        #expect(ClockText.of(seconds: 59 * 60 + 59) == "59:59")
        #expect(ClockText.of(ms: 3_599_999) == "59:59")
        #expect(ClockText.of(ms: 3_600_000) == "1:00:00")
        #expect(ClockText.of(seconds: 3600) == "1:00:00")
        #expect(ClockText.of(ms: (67 * 60 + 22) * 1000 + 999) == "1:07:22")
        #expect(ClockText.of(seconds: 10 * 3600 + 5 * 60 + 9) == "10:05:09")
        #expect(ClockText.of(ms: 125 * 3_600_000) == "125:00:00")
        #expect(ClockText.of(seconds: -3) == "0:00")
    }

    @Test func todaysTimeAgainstTheDailyGoal() {
        #expect(HomeSummary.minutes(0) == 0)
        #expect(HomeSummary.minutes(59_999) == 0)
        #expect(HomeSummary.minutes(12 * 60_000 + 30_000) == 12)
        #expect(HomeSummary.minutes(-5) == 0)
        #expect(HomeSummary.goalProgress(practisedMs: 10 * 60_000, goalMinutes: 20) == 0.5)
        #expect(HomeSummary.goalProgress(practisedMs: 45 * 60_000, goalMinutes: 20) == 1)
        #expect(HomeSummary.goalProgress(practisedMs: -1, goalMinutes: 20) == 0)
        #expect(HomeSummary.goalProgress(practisedMs: 0, goalMinutes: 0) == 1)
    }
}
