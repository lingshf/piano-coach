import Foundation
import ScoreCore
import Testing

/// A `fixtures/metronome/metronome.json` case (R14).
@testable import Practice

struct MetronomeFixture {
    struct BeatClick {
        var measure: Int
        var occurrence: Int
        var quarter: Double
        var timeMs: Double
        var accent: Bool
    }

    var id: String
    var events: [ExpectedEvent]
    var measures: [MetronomePlan.Measure]
    var tempoMap: [TempoPoint]
    var tempoPercent: Int
    var countInBeats: Int
    var beatMs: Double
    var firstEventMs: Double
    var countIn: [MetronomePlan.Click]
    var clicks: [BeatClick]

    static func all() throws -> [MetronomeFixture] {
        let object = try Fixtures.json("metronome/metronome.json") as! [String: Any]
        return try (object["cases"] as! [[String: Any]]).map(MetronomeFixture.init)
    }

    init(_ object: [String: Any]) throws {
        let score = try Fixtures.json(object["score"] as! String) as! [String: Any]
        let events = (score[object["hands"] as! String] as! [[String: Any]]).map(Fixtures.event)
        let number = { (value: Any?) in (value as! NSNumber).doubleValue }
        id = object["id"] as! String
        self.events = Fixtures.section(object["section"]).map { $0.select(events) } ?? events
        measures = (score["measures"] as! [[String: Any]]).map {
            MetronomePlan.Measure(
                measure: $0["measure"] as! Int, occurrence: $0["occurrence"] as! Int, quarter: number($0["quarter"]),
                length: number($0["length"]))
        }
        tempoMap = (score["tempoMap"] as! [[String: Any]]).map {
            TempoPoint(quarter: number($0["quarter"]), bpm: number($0["bpm"]))
        }
        tempoPercent = object["tempoPercent"] as! Int
        let expected = object["expected"] as! [String: Any]
        countInBeats = expected["countInBeats"] as! Int
        beatMs = number(expected["beatMs"])
        firstEventMs = number(expected["firstEventMs"])
        countIn = (expected["countIn"] as! [[String: Any]]).map {
            MetronomePlan.Click(timeMs: number($0["timeMs"]), accent: $0["accent"] as! Bool)
        }
        clicks = (expected["clicks"] as! [[String: Any]]).map {
            BeatClick(
                measure: $0["measure"] as! Int, occurrence: $0["occurrence"] as! Int, quarter: number($0["quarter"]),
                timeMs: number($0["timeMs"]), accent: $0["accent"] as! Bool)
        }
    }
}
@Suite("R14 count-in and metronome")
struct MetronomePlanTests {
    static let tolerance = 1e-6

    @Test func everyFixtureCaseMatches() throws {
        let fixtures = try MetronomeFixture.all()
        #expect(fixtures.count == 8)
        for fixture in fixtures {
            let plan = try #require(
                MetronomePlan(
                    events: fixture.events, measures: fixture.measures, tempoMap: fixture.tempoMap,
                    tempoPercent: fixture.tempoPercent), "\(fixture.id)")
            #expect(plan.countInBeats == fixture.countInBeats, "\(fixture.id)")
            #expect(abs(plan.beatMs - fixture.beatMs) < Self.tolerance, "\(fixture.id)")
            #expect(abs(plan.firstEventMs - fixture.firstEventMs) < Self.tolerance, "\(fixture.id)")
            #expect(plan.countIn.count == fixture.countIn.count, "\(fixture.id)")
            for (got, want) in zip(plan.countIn, fixture.countIn) {
                #expect(abs(got.timeMs - want.timeMs) < Self.tolerance && got.accent == want.accent, "\(fixture.id)")
            }
            #expect(plan.clicks.count == fixture.clicks.count, "\(fixture.id)")
            for (got, want) in zip(plan.clicks, fixture.clicks) {
                #expect(
                    got.measure == want.measure && got.occurrence == want.occurrence && got.quarter == want.quarter
                        && abs(got.click.timeMs - want.timeMs) < Self.tolerance && got.click.accent == want.accent,
                    "\(fixture.id) m. \(want.measure) q. \(want.quarter)")
            }
        }
    }

    @Test func theFirstEventIsDueWhereTheTempoSessionExpectsIt() throws {
        for fixture in try MetronomeFixture.all() {
            let plan = try #require(
                MetronomePlan(
                    events: fixture.events, measures: fixture.measures, tempoMap: fixture.tempoMap,
                    tempoPercent: fixture.tempoPercent))
            let session = try TempoSession(
                events: fixture.events, markedBpm: fixture.tempoMap[0].bpm, tempoMap: fixture.tempoMap,
                tempoPercent: fixture.tempoPercent, countInBeats: plan.countInBeats)
            #expect(abs(session.due[0] - plan.firstEventMs) < Self.tolerance, "\(fixture.id)")
            #expect(abs(session.beatMs - plan.beatMs) < Self.tolerance, "\(fixture.id)")
        }
    }

    @Test func theCountInIsOneBarOfAtLeastTwoQuarters() {
        let bar = { (lengths: [Double]) in
            MetronomePlan.countInBeats(
                lengths.enumerated().map { MetronomePlan.Measure(measure: $0.offset, quarter: 0, length: $0.element) })
        }
        #expect(bar([4, 4]) == 4)
        #expect(bar([3]) == 3)
        #expect(bar([1.5, 1.5]) == 2)
        #expect(bar([1, 3, 3]) == 3)
        #expect(bar([1]) == 2)
        #expect(bar([4, 2]) == 4)
    }

    @Test func theScheduleHasTheMeasureClicksOnlyWithTheMetronome() throws {
        let events = (0..<4).map { ExpectedEvent(quarter: Double($0), measure: 1, beat: Double($0) + 1, pitches: [60]) }
        let plan = try #require(
            MetronomePlan(
                events: events, measures: [MetronomePlan.Measure(measure: 1, quarter: 0, length: 4)],
                tempoMap: [TempoPoint(quarter: 0, bpm: 120)], tempoPercent: 100))
        #expect(plan.schedule(metronome: false) == plan.countIn)
        #expect(plan.schedule(metronome: true).map(\.timeMs) == [0, 500, 1000, 1500, 2000, 2500, 3000, 3500])
        #expect(plan.schedule(metronome: true).map(\.accent) == [true, false, false, false, true, false, false, false])
    }

    @Test func noEventsOrMeasuresGiveNoPlan() {
        let event = ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60])
        let measure = MetronomePlan.Measure(measure: 1, quarter: 0, length: 4)
        let map = [TempoPoint(quarter: 0, bpm: 120)]
        #expect(MetronomePlan(events: [], measures: [measure], tempoMap: map, tempoPercent: 100) == nil)
        #expect(MetronomePlan(events: [event], measures: [], tempoMap: map, tempoPercent: 100) == nil)
        #expect(MetronomePlan(events: [event], measures: [measure], tempoMap: [], tempoPercent: 100) == nil)
    }

    @Test func plainScoreMeasuresFollowTheTimemap() throws {
        let score = try Fixtures.verovio("minuet-in-g")
        let measures = ExpectedEventBuilder.metronomeMeasures(timemap: score.timemap, mei: score.mei)
        #expect(!measures.isEmpty)
        #expect(measures.allSatisfy { $0.occurrence == 1 && abs($0.length - 3) < 1e-9 })
        #expect(zip(measures, measures.dropFirst()).allSatisfy { $1.quarter == $0.quarter + $0.length })
    }
}
@Suite("R14 metronome clicks")
struct MetronomeClickTests {
    typealias A = MetronomeClicks.Action

    static func schedule(_ times: [Double], accents: Set<Int> = [0]) -> [MetronomePlan.Click] {
        times.enumerated().map { MetronomePlan.Click(timeMs: $0.element, accent: accents.contains($0.offset)) }
    }

    @Test func eachClickIsQuietShortAndReleasedBeforeTheNext() {
        var clicks = MetronomeClicks()
        let schedule = Self.schedule([0, 500, 1_000, 1_500], accents: [0, 3])
        var log: [A] = []
        for ms in stride(from: 0.0, through: 1_550.0, by: 10.0) {
            log += clicks.advance(songMs: ms, schedule: schedule)
        }
        #expect(
            log == [
                .on(pitch: 96, velocity: 56), .off(pitch: 96),
                .on(pitch: 89, velocity: 40), .off(pitch: 89),
                .on(pitch: 89, velocity: 40), .off(pitch: 89),
                .on(pitch: 96, velocity: 56),
            ])
        #expect(MetronomeClicks.accentVelocity < 90 && MetronomeClicks.clickVelocity < MetronomeClicks.accentVelocity)
        #expect(clicks.sounding == 96)
        #expect(clicks.releaseAll() == [.off(pitch: 96)])
        #expect(clicks.releaseAll().isEmpty)
    }

    @Test func clicksMissedBetweenCallsAreSkippedNotPlayedLate() {
        var clicks = MetronomeClicks()
        let schedule = Self.schedule([0, 500, 1_000, 1_500])
        // At 1 030 ms the 1 000 ms click is still current (released at 1 060): it sounds for what is left.
        #expect(clicks.advance(songMs: 1_030, schedule: schedule) == [.on(pitch: 89, velocity: 40)])
        #expect(clicks.advance(songMs: 1_060, schedule: schedule) == [.off(pitch: 89)])
        // At 1 600 ms the 1 500 ms click was due to be released already: nothing sounds late.
        #expect(clicks.advance(songMs: 1_600, schedule: schedule).isEmpty)
        #expect(clicks.sounding == nil)
        #expect(clicks.advance(songMs: 9_000, schedule: schedule).isEmpty)
    }

    /// Two-bar count-in at 120 BPM with the metronome off: clicks at 0, 500, 1 000 and 1 500 ms, the first
    /// event at 2 000 ms. The clock stalls after the first click and resumes in the music at 3 000 ms: no
    /// count-in click may sound then (R14.3).
    @Test func aStaleCountInClickNeverSoundsDuringTheMusic() {
        var clicks = MetronomeClicks()
        let schedule = Self.schedule([0, 500, 1_000, 1_500])
        #expect(clicks.advance(songMs: 0, schedule: schedule) == [.on(pitch: 96, velocity: 56)])
        #expect(clicks.advance(songMs: 60, schedule: schedule) == [.off(pitch: 96)])
        #expect(clicks.advance(songMs: 3_000, schedule: schedule).isEmpty)
        #expect(clicks.sounding == nil)
        #expect(clicks.releaseAll().isEmpty)
    }

    @Test func clockStoppingMidClickLeavesNothingHeld() {
        // All-missed finish or pause right on a beat: the clock stops before the click's release time.
        var clicks = MetronomeClicks()
        let schedule = Self.schedule([1_000])
        #expect(clicks.advance(songMs: 1_000, schedule: schedule).count == 1)
        #expect(clicks.releaseAll() == [.off(pitch: 96)])
        // Rapid restart: a fresh value starts from the first click with nothing held.
        clicks = MetronomeClicks()
        #expect(clicks.sounding == nil)
        #expect(clicks.advance(songMs: 1_000, schedule: schedule) == [.on(pitch: 96, velocity: 56)])
    }
}
