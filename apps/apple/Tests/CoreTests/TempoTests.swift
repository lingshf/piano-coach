import Foundation
import InputCore
import ScoreCore
import Testing

@testable import Practice

/// A `fixtures/tempo/*.json` case.
private struct TempoFixture {
    var markedBpm: Double
    var tempoMap: [TempoPoint]?
    var section: Section?
    var tempoPercent: Int
    var countInBeats: Int
    var expected: [ExpectedEvent]
    var input: [[String: Any]]
    var reportAt: Int64
    var report: [String: Any]

    static let names =
        [
            "basic-grades", "chord-latest-note", "not-started", "overlapping-windows", "slow-tempo-pause",
            "window-edges", "wrong-note-cap",
        ].map { "tempo/\($0)" } + ["complex/tempo/section-slow-start-tempo", "complex/tempo/tempo-map-ornaments"]

    init(_ name: String) throws {
        let object = try Fixtures.json("\(name).json") as! [String: Any]
        tempoMap = (object["tempoMap"] as? [[String: Any]])?.map {
            TempoPoint(quarter: ($0["quarter"] as! NSNumber).doubleValue, bpm: ($0["bpm"] as! NSNumber).doubleValue)
        }
        markedBpm = (object["markedBpm"] as? NSNumber)?.doubleValue ?? tempoMap?.first?.bpm ?? 120
        section = Fixtures.section(object["section"])
        tempoPercent = object["tempoPercent"] as! Int
        countInBeats = object["countInBeats"] as! Int
        expected = (object["expected"] as! [[String: Any]]).map(Fixtures.event)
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
            section: fixture.section,
            markedBpm: fixture.markedBpm,
            tempoMap: fixture.tempoMap,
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
        #expect(slow.due == [3600.0, 7200.0])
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

    @Test func countInFollowsTheSelectedMeasureOfTheWholeScore() throws {
        // 3/4 with a lone first event per measure: a one-measure section must still count three.
        let events = [
            ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60]),
            ExpectedEvent(quarter: 3, measure: 2, beat: 1, pitches: [62]),
        ]
        let session = try TempoSession(events: events, section: Section(from: 1, to: 1), markedBpm: 120)
        #expect(session.countInBeats == 3 && session.due == [1500.0])
        let last = try TempoSession(events: events, section: Section(from: 2, to: 2), markedBpm: 120)
        #expect(last.countInBeats == 4)
        #expect(TempoSession.countIn(measureQuarters: 3) == 3)
        #expect(TempoSession.countIn(measureQuarters: 1.5) == 2)
        #expect(TempoSession.countIn(measureQuarters: nil) == 4)
        #expect(TempoSession.countIn(measureQuarters: 0) == 4)
    }

    @Test func measureQuartersComeFromTheScoreIncludingTheLastMeasure() throws {
        let minuet = try Fixtures.verovio("minuet-in-g")
        #expect(ExpectedEventBuilder.measureQuarters(1, timemap: minuet.timemap, mei: minuet.mei) == 3)
        #expect(ExpectedEventBuilder.measureQuarters(4, timemap: minuet.timemap, mei: minuet.mei) == 3)
        #expect(ExpectedEventBuilder.measureQuarters(8, timemap: minuet.timemap, mei: minuet.mei) == 3)
        #expect(ExpectedEventBuilder.measureQuarters(99, timemap: minuet.timemap, mei: minuet.mei) == nil)
    }
}

/// A manual clock for `InputTimeline`.
private final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int64 = 0
    var ms: Int64 {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

@Suite("R6 arrival stamps")
struct TempoArrivalTests {
    private func oneEvent() throws -> TempoSession {
        try TempoSession(
            events: [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60])], countInBeats: 0)
    }

    @Test func queuedNoteGradesAtArrivalAndHoldsExpiryBack() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var session = try oneEvent()
        clock.ms = 1_000
        session.start(atMs: timeline.now())
        clock.ms = 1_100
        let receipt = timeline.receive()
        // The main thread is late: the window has closed in wall time, but the note is still queued.
        clock.ms = 1_400
        let time = timeline.watermark()
        #expect(time.now == 1_400 && time.watermark == 1_100)
        #expect(session.update(atMs: time.watermark).isEmpty)
        #expect(session.play(pitch: 60, atMs: receipt.atMs) == .onTime)
        timeline.delivered(receipt)
        #expect(timeline.watermark().watermark == 1_400)
        #expect(session.report(atMs: 1_400).timing.onTime == 1)
    }

    @Test func expiryAdvancesOnceTheQueueIsEmpty() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var session = try oneEvent()
        session.start(atMs: 0)
        let receipt = timeline.receive()
        timeline.delivered(receipt)
        clock.ms = 251
        #expect(session.update(atMs: timeline.watermark().watermark) == [0])
    }

    @Test func noteStampedBeforePauseStillGradesAndPausedInputIsIgnored() throws {
        var session = try TempoSession(
            events: [
                ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60]),
                ExpectedEvent(quarter: 4, measure: 2, beat: 1, pitches: [62]),
            ],
            countInBeats: 0)
        #expect(session.play(pitch: 60, atMs: 0) == .ignored)
        session.start(atMs: 1_000)
        session.pause(atMs: 1_150)
        // Arrived at 1_120, handled after the pause.
        #expect(session.play(pitch: 60, atMs: 1_120) == .late)
        #expect(session.play(pitch: 62, atMs: 1_500) == .ignored)
        #expect(session.songTime(atMs: 9_000) == 150)
        session.resume(atMs: 10_000)
        // 62 is due at song 2_000 = 10_000 + 1_850.
        #expect(session.play(pitch: 62, atMs: 11_850) == .onTime)
        #expect(session.isFinished)
    }
}

@Suite("R6 arrival order across sources")
struct TempoInputOrderTests {
    /// What `TempoController.consume()` does on every handle and tick.
    private func consume(_ queue: inout TempoInputQueue, _ timeline: InputTimeline) -> [TempoSession.Result] {
        let mark = timeline.watermark()
        return queue.advance(firstPending: mark.firstPending, watermarkMs: mark.watermark)
    }

    @Test func keyboardWaitsBehindAnEarlierPendingMidiNote() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [
                    ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60]),
                    ExpectedEvent(quarter: 1, measure: 1, beat: 2, pitches: [62]),
                ],
                countInBeats: 0))
        queue.session.start(atMs: timeline.now())
        clock.ms = 250
        let midi = timeline.receive()
        clock.ms = 251
        #expect(consume(&queue, timeline).isEmpty)
        // The keyboard is handled at once while the MIDI note is still decoding.
        let key = timeline.arrive()
        queue.enqueue(pitch: 62, atMs: key.atMs, order: key.token)
        #expect(consume(&queue, timeline).isEmpty && queue.waitingCount == 1)
        timeline.delivered(midi)
        queue.enqueue(pitch: 60, atMs: midi.atMs, order: midi.token)
        #expect(consume(&queue, timeline) == [.late, .early])
        let report = queue.session.report(atMs: 251)
        #expect(report.timing.missed == 0 && report.timing.late == 1 && report.timing.early == 1)
    }

    @Test func chordIsGradedByItsLatestArrival() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60, 64])], countInBeats: 0))
        queue.session.start(atMs: timeline.now())
        let midi = timeline.receive()
        clock.ms = 150
        let key = timeline.arrive()
        queue.enqueue(pitch: 64, atMs: key.atMs, order: key.token)
        #expect(consume(&queue, timeline).isEmpty)
        timeline.delivered(midi)
        queue.enqueue(pitch: 60, atMs: midi.atMs, order: midi.token)
        #expect(consume(&queue, timeline) == [.match, .late])
        #expect(queue.session.report(atMs: 150).grades.first?.offsetMs == 150)
    }

    @Test func notesFromOneCallbackKeepTheirOrderAndExpiryWaitsForTheQueue() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60])], countInBeats: 0))
        queue.session.start(atMs: 0)
        clock.ms = 240
        let midi = timeline.receive()
        clock.ms = 900
        #expect(consume(&queue, timeline).isEmpty && queue.session.nextEventIndex == 0)
        #expect(handOver([61, 60], midi, &queue, timeline) == [.wrong, .late])
        queue.clear()
        #expect(queue.waitingCount == 0)
    }

    /// MIDIManager's handoff: the callback's whole batch is queued, then released, then graded once.
    private func handOver(
        _ pitches: [UInt8], _ receipt: InputTimeline.Receipt, _ queue: inout TempoInputQueue,
        _ timeline: InputTimeline
    ) -> [TempoSession.Result] {
        var results: [TempoSession.Result] = []
        timeline.deliver(
            receipt,
            enqueue: { for pitch in pitches { queue.enqueue(pitch: pitch, atMs: receipt.atMs, order: receipt.token) } },
            completed: { results = consume(&queue, timeline) })
        return results
    }

    // Reviewer case (M0, afbf660): a chord callback delivered late is not expired between its notes.
    @Test func callbackChordIsNotExpiredBetweenItsMessages() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60, 64])], countInBeats: 0))
        queue.session.start(atMs: 0)
        let callback = timeline.receive()
        clock.ms = 400
        #expect(handOver([60, 64], callback, &queue, timeline) == [.match, .onTime])
        #expect(queue.session.report(atMs: 400).timing.missed == 0)
    }

    // Reviewer case (M0, afbf660): a buffered later keyboard note cannot split an earlier callback chord.
    @Test func bufferedKeyboardCannotSplitAnEarlierCallbackChord() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [
                    ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60, 64]),
                    ExpectedEvent(quarter: 1, measure: 1, beat: 2, pitches: [62]),
                ],
                countInBeats: 0))
        queue.session.start(atMs: 0)
        let callback = timeline.receive()
        clock.ms = 251
        let keyboard = timeline.arrive()
        queue.enqueue(pitch: 62, atMs: keyboard.atMs, order: keyboard.token)
        #expect(consume(&queue, timeline).isEmpty)
        #expect(handOver([60, 64], callback, &queue, timeline) == [.match, .onTime, .early])
        #expect(queue.session.report(atMs: 251).timing.missed == 0)
    }

    @Test func emptyCallbackStillReleasesAndGradesWaitingNotes() throws {
        let clock = ManualClock()
        let timeline = InputTimeline { clock.ms }
        var queue = TempoInputQueue(
            session: try TempoSession(
                events: [ExpectedEvent(quarter: 0, measure: 1, beat: 1, pitches: [60])], countInBeats: 0))
        queue.session.start(atMs: 0)
        let callback = timeline.receive()
        clock.ms = 20
        let keyboard = timeline.arrive()
        queue.enqueue(pitch: 60, atMs: keyboard.atMs, order: keyboard.token)
        #expect(consume(&queue, timeline).isEmpty)
        #expect(handOver([], callback, &queue, timeline) == [.onTime])
    }
}

@Suite("R6 metronome clicks")
struct MetronomeClickTests {
    typealias A = MetronomeClicks.Action

    @Test func eachClickIsReleasedBeforeTheNextAndAccentsTheBar() {
        var clicks = MetronomeClicks()
        let beat = 500.0
        var log: [A] = []
        for ms in stride(from: 0.0, through: 1_550.0, by: 10.0) {
            log += clicks.advance(songMs: ms, beatMs: beat, countInBeats: 3, metronome: true)
        }
        #expect(
            log == [
                .on(pitch: 96, velocity: 110), .off(pitch: 96),
                .on(pitch: 89, velocity: 70), .off(pitch: 89),
                .on(pitch: 89, velocity: 70), .off(pitch: 89),
                .on(pitch: 96, velocity: 110),
            ])
        #expect(clicks.sounding == 96)
        #expect(clicks.releaseAll() == [.off(pitch: 96)])
        #expect(clicks.releaseAll().isEmpty)
    }

    @Test func metronomeOffClicksOnlyTheCountIn() {
        var clicks = MetronomeClicks()
        var ons = 0
        for ms in stride(from: 0.0, through: 3_000.0, by: 10.0) {
            ons +=
                clicks.advance(songMs: ms, beatMs: 500, countInBeats: 2, metronome: false).filter {
                    if case .on = $0 { return true } else { return false }
                }.count
        }
        #expect(ons == 2 && clicks.sounding == nil)
    }

    @Test func clockStoppingMidClickLeavesNothingHeld() {
        // All-missed finish or pause right on a beat: the clock stops before the click's release time.
        var clicks = MetronomeClicks()
        #expect(clicks.advance(songMs: 1_000, beatMs: 500, countInBeats: 0, metronome: true).count == 1)
        #expect(clicks.releaseAll() == [.off(pitch: 96)])
        // Rapid restart: a fresh value starts from beat 0 with nothing held.
        clicks = MetronomeClicks()
        #expect(clicks.sounding == nil)
        #expect(
            clicks.advance(songMs: 0, beatMs: 500, countInBeats: 4, metronome: true) == [.on(pitch: 96, velocity: 110)])
    }
}
