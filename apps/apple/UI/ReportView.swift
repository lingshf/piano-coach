import Practice
import SwiftUI

/// Wrong-note report (R5): totals, passes, wrong notes and the measures with most errors.
struct ReportView: View {
    let report: PracticeReport
    /// These stars beat the profile's best for the piece (R9).
    var newBest = false
    let completion: ReportCompletion
    @Environment(\.dismiss) private var dismiss
    /// An action was taken: the sheet is going, so a second tap does nothing.
    @State private var finished = false

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section {
                    LabeledContent("Stars") {
                        StarsView(count: Stars.of(report), size: 18).accessibilityIdentifier("reportStars")
                    }
                    if newBest {
                        Label("New best!", systemImage: "sparkles")
                            .foregroundStyle(Style.accent)
                            .accessibilityIdentifier("newBest")
                    }
                    LabeledContent("Accuracy", value: report.accuracy.formatted(.percent.precision(.fractionLength(0))))
                    LabeledContent("Events completed", value: "\(report.completedEvents)")
                    LabeledContent("Right first time", value: "\(report.firstTryEvents)")
                    LabeledContent("Wrong notes", value: "\(report.wrongNoteCount)")
                    LabeledContent(
                        "Practice time",
                        value: Duration.milliseconds(report.elapsedMs).formatted(.time(pattern: .minuteSecond)))
                    LabeledContent("Clean passes in a row", value: "\(report.streak)")
                    if report.goalReached {
                        Label("Goal reached", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    }
                }
                MostMistakesSection(focus: completion.focus) { section in finish { completion.practise(section) } }
                if !report.passes.isEmpty {
                    SwiftUI.Section("Passes") {
                        ForEach(Array(report.passes.enumerated()), id: \.offset) { index, pass in
                            LabeledContent("Pass \(index + 1)") {
                                if pass.clean {
                                    Label("Clean", systemImage: "checkmark").foregroundStyle(.green)
                                } else {
                                    Text("\(pass.wrongNotes) wrong")
                                }
                            }
                        }
                    }
                }
                if !report.measureErrors.isEmpty {
                    SwiftUI.Section("Errors by measure") {
                        ForEach(report.measureErrors.sorted { $0.errors > $1.errors }, id: \.measure) { item in
                            LabeledContent("Measure \(item.measure)", value: "\(item.errors)")
                        }
                    }
                }
                if !report.wrongNotes.isEmpty {
                    SwiftUI.Section("Wrong notes") {
                        ForEach(Array(report.wrongNotes.enumerated()), id: \.offset) { _, note in
                            VStack(alignment: .leading) {
                                Text(
                                    "Measure \(note.measure), beat \(note.beat.formatted(.number.precision(.fractionLength(0...2))))"
                                )
                                Text(
                                    "Played \(KeyboardView.name(of: note.played)), expected \(note.expected.map(KeyboardView.name(of:)).joined(separator: " "))"
                                )
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Practice report")
            .toolbar {
                ReportToolbar(back: { finish(completion.back) }, again: { finish(completion.again) })
            }
        }
        .interactiveDismissDisabled()
    }

    private func finish(_ action: () -> Void) {
        guard !finished else { return }
        finished = true
        dismiss()
        action()
    }
}
