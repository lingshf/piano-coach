import Foundation
import Testing

@testable import Practice

@Suite("Practice settings")
struct PracticeSettingsTests {
    @Test func theDefaultsPractiseBothHandsInWaitModeOverTheWholePiece() {
        let settings = PracticeSettings()
        #expect(settings.hands == .both)
        #expect(settings.section == nil)
        #expect(settings.mode == .wait)
        #expect(settings.tempoPercent == 100)
        #expect(!settings.metronome)
        #expect(settings.goal == PracticeSession.defaultGoal)
        #expect(settings.summary == "Both · Wait")
    }

    @Test func theSummaryNamesHandsTempoAndMeasures() {
        let tempo = PracticeSettings(hands: .right, section: Section(from: 5, to: 12), mode: .tempo, tempoPercent: 75)
        #expect(tempo.summary == "Right · 75 % · m. 5–12")
        let wait = PracticeSettings(hands: .left, section: Section(from: 3, to: 3), mode: .wait, tempoPercent: 75)
        #expect(wait.summary == "Left · Wait · m. 3")
        let repeated = PracticeSettings(section: Section(from: 8, to: 2, fromOccurrence: 2), mode: .tempo)
        #expect(repeated.summary == "Both · 100 % · m. 8 (time 2)–2")
        let oneRepeatedMeasure = PracticeSettings(section: Section(from: 4, to: 4, fromOccurrence: 2))
        #expect(oneRepeatedMeasure.summary == "Both · Wait · m. 4 (time 2)–4")
    }

    @Test func storedSettingsWithoutTheMetronomeDecodeWithItOffAndIgnoreACountIn() throws {
        let old = #"{"hands":"right","mode":"tempo","tempoPercent":75,"goal":2,"countIn":"twoBars"}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        #expect(settings == PracticeSettings(hands: .right, mode: .tempo, tempoPercent: 75, metronome: false, goal: 2))
        let on = PracticeSettings(section: Section(from: 2, to: 5), metronome: true)
        #expect(try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(on)) == on)
    }

    @Test func aPresetTempoIsRecognisedAndACustomOneIsNot() {
        #expect(PracticeSettings.tempoPresets == [50, 75, 90, 100])
        #expect(PracticeSettings(tempoPercent: 90).tempoPreset == 90)
        #expect(PracticeSettings(tempoPercent: 85).tempoPreset == nil)
    }

    @Test func validationKeepsTempoGoalAndSectionInRange() {
        let settings = PracticeSettings(section: Section(from: 0, to: 40), tempoPercent: 300, goal: 0)
            .validated(measures: 1...16)
        #expect(settings.tempoPercent == TempoSession.tempoPercentRange.upperBound)
        #expect(settings.goal == 1)
        #expect(settings.section == Section(from: 1, to: 16))
        let slow = PracticeSettings(tempoPercent: 10, goal: 99).validated(measures: 1...16)
        #expect(slow.tempoPercent == TempoSession.tempoPercentRange.lowerBound)
        #expect(slow.goal == PracticeSettings.goalRange.upperBound)
        #expect(slow.section == nil)
        let valid = PracticeSettings(hands: .right, section: Section(from: 5, to: 12), mode: .tempo, tempoPercent: 75)
        #expect(valid.validated(measures: 1...16) == valid)
    }

    @Test func clampingASectionKeepsItsDirectionAndPass() {
        #expect(
            Section(from: 12, to: 3, fromOccurrence: 2).clamped(to: 4...10)
                == Section(from: 10, to: 4, fromOccurrence: 2))
        #expect(Section(from: 5, to: 12).clamped(to: 1...20) == Section(from: 5, to: 12))
    }

    @Test func withoutRepeatsMovingOneEndPushesTheOther() {
        let once = { (_: Int) in 1 }
        let section = Section(from: 5, to: 8)
        #expect(section.movingStart(to: 10, keepsOrder: true, timesPlayed: once) == Section(from: 10, to: 10))
        #expect(section.movingStart(to: 6, keepsOrder: true, timesPlayed: once) == Section(from: 6, to: 8))
        #expect(section.movingEnd(to: 3, keepsOrder: true, timesPlayed: once) == Section(from: 3, to: 3))
        #expect(section.movingEnd(to: 12, keepsOrder: true, timesPlayed: once) == Section(from: 5, to: 12))
    }

    @Test func withRepeatsTheEndsMoveIndependentlyAndThePassStaysPlayable() {
        // Measures 1–8 are played twice, the rest once.
        let timesPlayed = { (measure: Int) in measure <= 8 ? 2 : 1 }
        let section = Section(from: 6, to: 8, fromOccurrence: 2)
        #expect(
            section.movingEnd(to: 2, keepsOrder: false, timesPlayed: timesPlayed)
                == Section(from: 6, to: 2, fromOccurrence: 2))
        #expect(
            section.movingStart(to: 7, keepsOrder: false, timesPlayed: timesPlayed)
                == Section(from: 7, to: 8, fromOccurrence: 2))
        // Measure 12 is played once, so the start falls back to its first time.
        #expect(
            section.movingStart(to: 12, keepsOrder: false, timesPlayed: timesPlayed)
                == Section(from: 12, to: 8, fromOccurrence: 1))
    }
}
