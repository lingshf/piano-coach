import Testing

@testable import Practice

@Suite("Practice screen")
struct PracticeScreenTests {
    @Test func theProgressNamesThePassTheGoalAndTheMeasure() {
        #expect(PracticeProgress.wait(pass: 2, streak: 1, goal: 3, measure: 8) == "Pass 2 · Clean 1/3 · m. 8")
        #expect(PracticeProgress.wait(pass: 1, streak: 0, goal: 3, measure: nil) == "Pass 1 · Clean 0/3")
        #expect(PracticeProgress.tempo(bpm: 59.6, measure: 3) == "♩=60 · m. 3")
        #expect(PracticeProgress.demo(measure: 12) == "Demo · m. 12")
        #expect(PracticeProgress.demo(measure: nil) == "Demo")
    }

    @Test func eachShortcutHasItsOwnKey() {
        let keys = PracticeShortcut.allCases.map(\.key)
        #expect(Set(keys).count == keys.count)
        #expect(PracticeShortcut.action(forKey: " ") == .playPause)
        #expect(PracticeShortcut.action(forKey: "R") == .restart)
        #expect(PracticeShortcut.action(forKey: "d") == .demo)
        #expect(PracticeShortcut.action(forKey: "h") == .hands)
        #expect(PracticeShortcut.action(forKey: "[") == .previousSection)
        #expect(PracticeShortcut.action(forKey: "]") == .nextSection)
        #expect(PracticeShortcut.action(forKey: "\u{1B}") == .back)
        #expect(PracticeShortcut.action(forKey: "x") == nil)
    }

    @Test func theHandsShortcutCyclesBothRightLeft() {
        #expect(HandSelection.both.next == .right)
        #expect(HandSelection.right.next == .left)
        #expect(HandSelection.left.next == .both)
        #expect(PracticeSettings(hands: .left).cyclingHands().hands == .both)
    }

    @Test func aSectionMovesByItsOwnLength() {
        let section = Section(from: 5, to: 8)
        #expect(section.shifted(by: 1, within: 1...31) == Section(from: 9, to: 12))
        #expect(section.shifted(by: -1, within: 1...31) == Section(from: 1, to: 4))
        #expect(Section(from: 7, to: 7).shifted(by: 1, within: 1...31) == Section(from: 8, to: 8))
    }

    @Test func aSectionStopsAtTheEndsOfTheScore() {
        #expect(Section(from: 3, to: 6).shifted(by: -1, within: 1...31) == Section(from: 1, to: 4))
        #expect(Section(from: 25, to: 30).shifted(by: 1, within: 1...31) == Section(from: 26, to: 31))
        #expect(Section(from: 28, to: 31).shifted(by: 1, within: 1...31) == Section(from: 28, to: 31))
        #expect(Section(from: 1, to: 40).shifted(by: 1, within: 1...31) == Section(from: 1, to: 31))
    }

    @Test func aMovedSectionStartsAtTheFirstTimeThrough() {
        let repeated = Section(from: 9, to: 12, fromOccurrence: 2)
        #expect(repeated.shifted(by: 1, within: 1...31) == Section(from: 13, to: 16))
        // A section running back to an earlier measure played later (R8.10) moves as one measure.
        #expect(Section(from: 8, to: 2, fromOccurrence: 2).shifted(by: 1, within: 1...31) == Section(from: 9, to: 9))
    }

    @Test func theWholePieceHasNoNeighbour() {
        let settings = PracticeSettings(hands: .right, mode: .tempo, tempoPercent: 75)
        #expect(settings.shiftingSection(by: 1, within: 1...31) == settings)
        let section = PracticeSettings(section: Section(from: 1, to: 4)).shiftingSection(by: 1, within: 1...31)
        #expect(section.section == Section(from: 5, to: 8))
    }
}
