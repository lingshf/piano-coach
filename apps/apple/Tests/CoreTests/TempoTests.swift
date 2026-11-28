import Foundation
import InputCore
import Testing

@testable import Practice

/// A `fixtures/tempo/*.json` case.
private struct TempoFixture {
    var markedBpm: Double
    var tempoPercent: Int
    var countInBeats: Int
    var expected: [ExpectedEvent]
    var input: [[String: Any]]
    var reportAt: Int64
    var report: [String: Any]

    static let names = [
        "basic-grades", "chord-latest-note", "not-started", "overlapping-windows", "slow-tempo-pause",
        "window-edges", "wrong-note-cap",
    ]

    init(_ name: String) throws {
        let object = try Fixtures.json("tempo/\(name).json") as! [String: Any]
        markedBpm = (object["markedBpm"] as! NSNumber).doubleValue
        tempoPercent = object["tempoPercent"] as! Int
        countInBeats = object["countInBeats"] as! Int
        expected = (object["expected"] as! [[String: Any]]).map {
            ExpectedEvent(
                quarter: ($0["quarter"] as! NSNumber).doubleValue,
                measure: $0["measure"] as! Int,
                beat: ($0["beat"] as! NSNumber).doubleValue,
                pitches: ($0["pitches"] as! [Int]).map { UInt8($0) }
            )
        }
        input = object["input"] as! [[String: Any]]
        reportAt = Int64(object["reportAt"] as! Int)
        report = object["report"] as! [String: Any]
    }
}

private func close(_ a: Double, _ b: Any?) -> Bool {
    abs(a - (b as! NSNumber).doubleValue) < 1e-6
}

@Suite("R6 tempo fixtures")
struct TempoFixtureTests {
    @Test(arguments: TempoFixture.names)
    func replay(name: String) throws {
        let fixture = try TempoFixture(name)
        var session = try TempoSession(
            events: fixture.expected,
            markedBpm: fixture.markedBpm,
            tempoPercent: fixture.tempoPercent,
            countInBeats: fixture.countInBeats
        )
        for step in fixture.input {
            let t = Int64(step["t"] as! Int)
            switch step["type"] as! String {
            case "start": session.start(atMs: t)
            case "pause": session.pause(atMs: t)
            case "resume": session.resume(atMs: t)
            case let type:
                let status: UInt8 = type == "on" ? 0x90 : 0x80
                let pitch = UInt8(step["pitch"] as! Int)
                let velocity = UInt8(step["velocity"] as? Int ?? 0)
                var result = TempoSession.Result.ignored
                if case .on(let pitch, _) = MIDIDecoder.decode(bytes: [status, pitch, velocity]).first {
                    result = session.play(pitch: pitch, atMs: t)
                }
                #expect(result.rawValue == step["result"] as? String, "\(name) t=\(t)")
            }
        }
        let report = session.report(atMs: fixture.reportAt)
        let want = fixture.report
        #expect(report.totalEvents == want["totalEvents"] as! Int)
        #expect(report.completedEvents == want["completedEvents"] as! Int)
        #expect(report.firstTryEvents == want["firstTryEvents"] as! Int)
        #expect(close(report.accuracy, want["accuracy"]))
        #expect(report.wrongNoteCount == want["wrongNoteCount"] as! Int)
        #expect(close(report.elapsedMs, want["elapsedMs"]), "\(name) elapsed \(report.elapsedMs)")
        #expect(report.finished == want["finished"] as! Bool)

        let grades = want["grades"] as! [[String: Any]]
        #expect(report.grades.count == grades.count)
        for (got, row) in zip(report.grades, grades) {
            #expect(got.event == row["event"] as! Int)
            #expect(got.measure == row["measure"] as! Int)
            #expect(close(got.beat, row["beat"]))
            #expect(got.grade.rawValue == row["grade"] as! String, "\(name) event \(got.event)")
            if let offset = got.offsetMs {
                #expect(close(offset, row["offsetMs"]), "\(name) event \(got.event)")
            } else {
                #expect(row["offsetMs"] is NSNull)
            }
        }

        let timing = want["timing"] as! [String: Any]
        #expect(report.timing.onTime == timing["onTime"] as! Int)
        #expect(report.timing.early == timing["early"] as! Int)
        #expect(report.timing.late == timing["late"] as! Int)
        #expect(report.timing.missed == timing["missed"] as! Int)
        #expect(close(report.timing.meanOffsetMs, timing["meanOffsetMs"]))
        #expect(close(report.timing.meanAbsOffsetMs, timing["meanAbsOffsetMs"]))

        let wrongNotes = (want["wrongNotes"] as! [[String: Any]]).map {
            TempoWrongNote(
                event: $0["event"] as! Int,
                measure: $0["measure"] as! Int,
                beat: ($0["beat"] as! NSNumber).doubleValue,
                expected: ($0["expected"] as! [Int]).map { UInt8($0) },
                played: UInt8($0["played"] as! Int)
            )
        }
        #expect(report.wrongNotes == wrongNotes)
        let measureErrors = (want["measureErrors"] as! [[String: Int]]).map {
            MeasureErrors(measure: $0["measure"]!, errors: $0["errors"]!)
        }
        #expect(report.measureErrors == measureErrors)
    }
}

@Suite("R6 tempo setup")
struct TempoSetupTests {
    @Test func clampsTempoAndDerivesCountInFromFirstMeasure() throws {
        // 3/4: the first measure holds three quarters.
        let events = [
            ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60]),
            ExpectedEvent(quarter: 3, measure: 2, beat: 1, pitches: [62]),
        ]
        let slow = try TempoSession(events: events, markedBpm: 100, tempoPercent: 10)
        #expect(slow.tempoPercent == 50 && slow.bpm == 50 && slow.countInBeats == 3)
        #expect(slow.due == [3 * 1200, 6 * 1200])
        #expect(slow.countInClicks == [0, 1200, 2400])
        #expect(try TempoSession(events: events, tempoPercent: 500).tempoPercent == 120)
    }

    @Test func updateMissesExpiredEventsAndAdvancesTheCursor() throws {
        var session = try TempoSession(
            events: [
                ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60]),
                ExpectedEvent(quarter: 1, measure: 1, beat: 2, pitches: [62]),
            ],
            countInBeats: 0
        )
        session.start(atMs: 1_000)
        #expect(session.update(atMs: 1_250).isEmpty)
        #expect(session.update(atMs: 1_251) == [0])
        #expect(session.nextEventIndex == 1)
        session.restart()
        #expect(!session.isStarted && session.nextEventIndex == 0)
    }

    @Test func inTimeScriptGradesOnTimeWithOneWrongNote() throws {
        let events = [
            ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60, 64]),
            ExpectedEvent(quarter: 1, measure: 1, beat: 2, pitches: [62]),
            ExpectedEvent(quarter: 2, measure: 1, beat: 3, pitches: [64]),
        ]
        var session = try TempoSession(events: events, markedBpm: 100, tempoPercent: 80, countInBeats: 2)
        let script = FakePianoScript.inTime(
            name: "t", chords: events.map(\.pitches), dueMs: session.due, wrongBefore: 1)
        for step in script.steps {
            switch step.action {
            case .start: session.start(atMs: step.atMs)
            case .noteOn(let pitch, _): _ = session.play(pitch: pitch, atMs: step.atMs)
            default: break
            }
        }
        let report = session.report(atMs: script.durationMs)
        #expect(report.finished && report.timing.onTime == 3 && report.wrongNoteCount == 1)
        #expect(report.firstTryEvents == 2)
    }

    @Test func rejectsEmptySectionAndBadTempo() {
        let events = [ExpectedEvent(measure: 1, beat: 1, pitches: [60])]
        #expect(throws: TempoSession.SetupError.noExpectedEvents) {
            try TempoSession(events: events, section: Section(from: 3, to: 4))
        }
        #expect(throws: TempoSession.SetupError.invalidTempo) {
            try TempoSession(events: events, markedBpm: 0)
        }
    }
}
