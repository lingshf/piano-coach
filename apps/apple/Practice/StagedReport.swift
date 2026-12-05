/// The report of a session played as stages of their own (Practise in chunks R12.8, Hands in turn R13.7): every
/// pass of every stage together.
extension PracticeReport {
    /// One stage's report and how to number its wrong notes' events within the whole section.
    struct Stage {
        var report: PracticeReport
        var sectionEvent: (Int) -> Int
    }

    /// `totalEvents` is the whole section's; the counts, elapsed time, passes, wrong notes and `measureErrors` are
    /// summed over the stages in order, with wrong notes numbered by session pass and section event.
    static func combining(
        _ stages: [Stage], totalEvents: Int, streak: Int, goalReached: Bool, finished: Bool
    ) -> PracticeReport {
        let reports = stages.map(\.report)
        let sum = { (value: (PracticeReport) -> Int) in reports.reduce(0) { $0 + value($1) } }
        var wrongNotes: [WrongNote] = []
        var passOffset = 0
        var errors: [Int: Int] = [:]
        for stage in stages {
            for var note in stage.report.wrongNotes {
                note.pass += passOffset
                note.event = stage.sectionEvent(note.event)
                wrongNotes.append(note)
            }
            for item in stage.report.measureErrors {
                errors[item.measure, default: 0] += item.errors
            }
            passOffset += stage.report.passes.count
        }
        return PracticeReport(
            totalEvents: totalEvents,
            completedEvents: sum(\.completedEvents),
            firstTryEvents: sum(\.firstTryEvents),
            wrongNoteCount: sum(\.wrongNoteCount),
            elapsedMs: reports.reduce(0) { $0 + $1.elapsedMs },
            streak: streak,
            goalReached: goalReached,
            finished: finished,
            passes: reports.flatMap(\.passes),
            wrongNotes: Array(wrongNotes.prefix(PracticeSession.maxWrongNoteRecords)),
            measureErrors: errors.keys.sorted().map { MeasureErrors(measure: $0, errors: errors[$0]!) }
        )
    }
}
