import Foundation
import Testing

@testable import Practice
@testable import ScoreCore

/// Every bundled and library score can be played to its end in wait mode with each hand selection, playing exactly
/// the notes of each onset: a chord's notes together, a tied note held rather than struck again.
@Suite("Play-through of every bundled score")
struct PlayThroughTests {
    static let folders = ["scores", "complex/scores", "library/scores"]

    static var files: [String] {
        folders.flatMap { folder in
            let names =
                (try? FileManager.default.contentsOfDirectory(atPath: Fixtures.root.appendingPathComponent(folder).path))
                ?? []
            return names.filter { $0.hasSuffix(".musicxml") }.sorted().map { "\(folder)/\($0)" }
        }
    }

    @Test func everyBundledScoreIsFound() {
        #expect(Self.files.count >= 40)
    }

    @Test(arguments: files)
    func playsToTheEnd(file: String) throws {
        let text = try String(decoding: Fixtures.data(file), as: UTF8.self)
        let score = try #require(try PerformanceScore.parse(text), "\(file) does not parse")
        for hands in HandSelection.allCases {
            let events = score.events(hands).map(\.event)
            if hands == .both { #expect(!events.isEmpty, "\(file) has no events") }
            guard !events.isEmpty else { continue }
            let notes = Self.notes(score, hands)
            let tiedIn = Self.voicedPitches(notes.filter { $0.note.tieStop })
            let struck = Self.voicedPitches(notes.filter { !$0.note.tieStop })
            // A tie must end (in any voice: ties may cross voices) before its own voice strikes that pitch again.
            for (quarter, note) in notes where note.tieStart {
                let later = notes.filter {
                    $0.quarter > quarter && $0.note.midi == note.midi && $0.note.staff == note.staff
                }
                let stop = later.filter(\.note.tieStop).map(\.quarter).min()
                let strike = later.filter { !$0.note.tieStop && $0.note.voice == note.voice }.map(\.quarter).min()
                let continued = later.isEmpty || stop.map { s in strike.map { s <= $0 } ?? true } ?? false
                #expect(
                    continued,
                    "\(file) \(hands): tie from \(note.midi) at \(quarter.double) re-struck at \(strike?.double ?? 0)")
            }
            var session = try PracticeSession(events: events, goal: 1)
            var time: Int64 = 0
            for (k, event) in events.enumerated() {
                let label = "\(file) \(hands) event \(k) m.\(event.measure)/\(event.occurrence) beat \(event.beat)"
                #expect(!event.pitches.isEmpty, "\(label): no pitches")
                #expect(event.pitches.allSatisfy { (21...108).contains($0) }, "\(label): \(event.pitches) off the keys")
                let held = tiedIn[event.quarter, default: []].intersection(struck[event.quarter, default: []])
                #expect(held.isEmpty, "\(label): \(held.sorted()) is struck in the voice that holds it by a tie")
                #expect(session.currentIndex == k, "\(label): cursor at \(session.currentIndex)")
                guard session.currentIndex == k else { return }
                for pitch in event.pitches {
                    time += 10
                    let result = session.play(pitch: pitch, atMs: time)
                    #expect(result != .wrong && result != .ignored, "\(label): \(pitch) graded \(result)")
                }
            }
            #expect(session.isFinished, "\(file) \(hands): stopped at \(session.currentIndex) of \(events.count)")
            #expect(session.goalReached, "\(file) \(hands): goal not reached")
        }
    }

    /// The score's main notes in `hands`, in performance order.
    static func notes(_ score: PerformanceScore, _ hands: HandSelection) -> [(
        quarter: Fraction, note: PerformanceScore.Note
    )] {
        let twoStaves = score.partStaves[score.pianoPart] == 2
        return score.notes.filter { !$0.note.grace && hands.staves.contains(twoStaves ? $0.note.staff : 1) }
            .map { ($0.quarter, $0.note) }
    }

    /// For each onset, `staff/voice/pitch` keys of `notes`: a tie continues in the voice that started it.
    static func voicedPitches(_ notes: [(quarter: Fraction, note: PerformanceScore.Note)]) -> [Double: Set<String>] {
        var out: [Double: Set<String>] = [:]
        for (quarter, note) in notes {
            out[quarter.double, default: []].insert("\(note.staff)/\(note.voice)/\(note.midi)")
        }
        return out
    }
}
