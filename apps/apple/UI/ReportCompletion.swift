import Practice
import SwiftUI

/// How a report ends (docs/report-completion.md 4): Again, Back, or "Practise these measures" when R10 offers a
/// range. Every way out is one of these, so the report can't be swiped away.
struct ReportCompletion {
    /// "Most mistakes" and the range to offer, from the reported session's events.
    var focus: ReportFocus
    /// A new session with the current settings.
    var again: () -> Void
    /// Leaves the practice screen for the piece detail.
    var back: () -> Void
    /// A new session on the hotspot section, with the hands R10.7 chose.
    var practise: (Hotspots.Target) -> Void
}

/// The report's "Most mistakes" (R10's focus measures) and its "Practise these measures" button.
struct MostMistakesSection: View {
    let focus: ReportFocus
    let practise: (Hotspots.Target) -> Void

    var body: some View {
        if !focus.mostMistakes.isEmpty {
            SwiftUI.Section("Most mistakes") {
                ForEach(focus.mostMistakes, id: \.measure) { item in
                    Text("m. \(item.measure) · \(item.errors)")
                        .accessibilityLabel("Measure \(item.measure): \(item.errors) wrong")
                        .accessibilityIdentifier("reportMostMistakes")
                }
                if let target = focus.target, let title = focus.rangeTitle {
                    Button {
                        practise(target)
                    } label: {
                        LabeledContent("Practise these measures", value: title)
                    }
                    .accessibilityIdentifier("reportPractiseMeasures")
                }
            }
        }
    }
}

/// Back (Esc) and Again (Return) on a report's toolbar.
struct ReportToolbar: ToolbarContent {
    let back: () -> Void
    let again: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Back", action: back).accessibilityIdentifier("reportBack")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Again", action: again).accessibilityIdentifier("reportAgain")
        }
    }
}
