import Foundation
import InputCore
import Testing

@testable import Practice

@Suite("Fake piano scripts")
struct FakePianoScriptTests {
    /// The fake piano's MIDI, decoded as the app decodes a real device, gives the fixture results.
    @Test(arguments: PracticeFixture.names)
    func practiceFixtureReplays(name: String) throws {
        let fixture = try PracticeFixture(name)
        let script = try FakePianoScript(name: name, fixtureJSON: Fixtures.data("practice/\(name).json"))
        #expect(script.steps.count == fixture.input.count)
        var session = try PracticeSession(
            events: fixture.expected, section: fixture.section, goal: fixture.goal ?? PracticeSession.defaultGoal)
        for (step, want) in zip(script.steps, fixture.input) {
            #expect(step.atMs == want.t)
            switch step.action {
            case .pause: session.pause(atMs: step.atMs)
            case .resume: session.resume(atMs: step.atMs)
            case .start: Issue.record("practice fixtures have no start step")
            case .noteOn, .noteOff:
                var result: PracticeSession.Result?
                for message in MIDIDecoder.decode(words: step.action.midiWords) {
                    if case .on(let pitch, _) = message { result = session.play(pitch: pitch, atMs: step.atMs) }
                }
                #expect(result?.rawValue == want.result, "\(name) t=\(step.atMs)")
            }
        }
    }

    @Test func tempoFixturesParse() throws {
        let folder = Fixtures.root.appendingPathComponent("tempo")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
        #expect(files.count >= 7)
        for file in files {
            let data = try Data(contentsOf: folder.appendingPathComponent(file))
            let script = try FakePianoScript(name: file, fixtureJSON: data)
            let rows = (try JSONSerialization.jsonObject(with: data) as! [String: Any])["input"] as! [[String: Any]]
            #expect(script.steps.count == rows.count, "\(file)")
            #expect(zip(script.steps, script.steps.dropFirst()).allSatisfy { $0.atMs <= $1.atMs }, "\(file)")
            for (step, row) in zip(script.steps, rows) where row["type"] as? String == "on" {
                let velocity = UInt8(row["velocity"] as! Int)
                let decoded = MIDIDecoder.decode(words: step.action.midiWords)
                #expect(
                    decoded == [
                        velocity == 0
                            ? .off(pitch: UInt8(row["pitch"] as! Int))
                            : .on(pitch: UInt8(row["pitch"] as! Int), velocity: velocity)
                    ])
            }
        }
        let chordScript = try FakePianoScript(name: "x", fixtureJSON: Fixtures.data("tempo/chord-latest-note.json"))
        #expect(chordScript.steps.first?.action == .start)
    }

    @Test func playAlongWithOneWrongNote() throws {
        let chords: [[UInt8]] = [[60, 64], [62], [64]]
        let script = FakePianoScript.playAlong(name: "piece", chords: chords, wrongBefore: 1)
        var session = try PracticeSession(
            events: chords.enumerated().map {
                ExpectedEvent(measure: 1, beat: Double($0.offset + 1), pitches: $0.element)
            })
        var results: [PracticeSession.Result] = []
        for step in script.steps {
            for case .on(let pitch, _) in MIDIDecoder.decode(words: step.action.midiWords) {
                results.append(session.play(pitch: pitch, atMs: step.atMs))
            }
        }
        #expect(results == [.match, .eventCompleted, .wrong, .eventCompleted, .passCompleted])
        #expect(session.report(atMs: script.durationMs).passes == [PassSummary(wrongNotes: 1, clean: false)])
        #expect(script.steps.filter { if case .noteOff = $0.action { true } else { false } }.count == 5)
    }

    @Test func rejectsUnknownSteps() {
        let json = Data(#"{"input": [{"t": 0, "type": "tap"}]}"#.utf8)
        #expect(throws: FakePianoScript.ParseError.unknownStep("tap")) {
            try FakePianoScript(name: "bad", fixtureJSON: json)
        }
    }
}
