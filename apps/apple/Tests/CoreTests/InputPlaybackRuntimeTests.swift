import Foundation
import InputCore
import PlaybackCore
import Testing

@Suite("Input connection (R2.3)")
struct ConnectionGateTests {
    @Test func staleConnectionNotesAreDropped() throws {
        let fixture = try Fixtures.json("input/connection-switch.json") as! [String: Any]
        let steps = fixture["steps"] as! [[String: Any]]
        var gate = ConnectionGate()
        var tags: [Int] = []
        var checked = 0
        for step in steps {
            switch step["op"] as! String {
            case "connect":
                tags.append(gate.open())
            case "disconnect", "lost":
                gate.close()
            case "note":
                let tag = tags[(step["connection"] as! Int) - 1]
                #expect(gate.accepts(tag: tag) == (step["delivered"] as! Bool), "pitch \(step["pitch"]!)")
                checked += 1
            default:
                Issue.record("unknown op \(step)")
            }
        }
        #expect(checked == 9)
        #expect(!gate.accepts(tag: 0))
    }
}

/// Records what a `NoteOutput` would be asked to play.
private struct FakeOutput {
    var sounding: Set<UInt8> = []
    var log: [NoteAction] = []

    mutating func apply(_ actions: [NoteAction]) {
        for action in actions {
            log.append(action)
            switch action {
            case .on(let pitch):
                sounding.insert(pitch)
            case .off(let pitch):
                sounding.remove(pitch)
            }
        }
    }
}

@Suite("Demo cursor")
struct DemoCursorTests {
    private func schedule() throws -> PlaybackSchedule {
        let (timemap, mei, pitches) = try Fixtures.verovio("minuet-in-g")
        return PlaybackSchedule(timemap: timemap, mei: mei, pitches: pitches)
    }

    @Test func pauseAndResumeKeepHeldNotes() throws {
        let schedule = try schedule()
        let held = try #require(schedule.notes.first { $0.endMs - $0.startMs > 2 })
        let middle = (held.startMs + held.endMs) / 2
        var cursor = DemoCursor(schedule: schedule)
        var output = FakeOutput()

        output.apply(cursor.advance(to: middle))
        #expect(output.sounding.contains(held.pitch))

        output.apply(cursor.silence())
        #expect(output.sounding.isEmpty)
        #expect(cursor.positionMs == middle)

        output.apply(cursor.resume())
        #expect(output.sounding == Set(schedule.notesSounding(at: middle).map(\.pitch)))
        #expect(output.sounding.contains(held.pitch))

        output.apply(cursor.advance(to: held.endMs))
        #expect(output.log.last { $0 == .off(pitch: held.pitch) } != nil)
    }

    @Test func playingToTheEndLeavesNothingSounding() throws {
        let schedule = try schedule()
        var cursor = DemoCursor(schedule: schedule)
        var output = FakeOutput()
        var time = 0.0
        while !cursor.isAtEnd {
            time += 37
            output.apply(cursor.advance(to: time))
            if Int(time) % 1000 < 37 {
                output.apply(cursor.silence())
                output.apply(cursor.resume())
            }
        }
        #expect(output.sounding.isEmpty)
        let ons = output.log.filter { if case .on = $0 { true } else { false } }.count
        let offs = output.log.count - ons
        #expect(ons == offs)
        #expect(ons >= schedule.notes.count)
    }

    @Test func seekReleasesAndRestartsFromThere() throws {
        let schedule = try schedule()
        var cursor = DemoCursor(schedule: schedule)
        var output = FakeOutput()
        output.apply(cursor.advance(to: schedule.durationMs / 2))
        output.apply(cursor.seek(to: 0))
        #expect(output.sounding.isEmpty)
        #expect(cursor.positionMs == 0)
        let first = schedule.notes.filter { $0.startMs == schedule.notes[0].startMs }
        output.apply(cursor.advance(to: schedule.notes[0].startMs))
        #expect(output.sounding == Set(first.map(\.pitch)))
    }
}
