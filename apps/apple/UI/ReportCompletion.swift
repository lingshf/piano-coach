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

/// "Most mistakes" (R10's hotspots) and its "Practise these measures" button: the report's latest view, or the
/// piece detail's view of the profile's saved sessions.
struct MostMistakesSection: View {
    let focus: ReportFocus
    let practise: (Hotspots.Target) -> Void
    /// Prefix of the accessibility identifiers: "report" or "history".
    var identifierPrefix = "report"
    /// Shown under the list, e.g. which sessions were counted.
    var footer: String?

    var body: some View {
        if !focus.mostMistakes.isEmpty {
            SwiftUI.Section {
                ForEach(focus.mostMistakes, id: \.measure) { item in
                    Text("m. \(item.measure) · \(item.errors)")
                        .accessibilityLabel("Measure \(item.measure): \(item.errors) wrong")
                        .accessibilityIdentifier("\(identifierPrefix)MostMistakes")
                }
                if let target = focus.target, let title = focus.rangeTitle {
                    Button {
                        practise(target)
                    } label: {
                        LabeledContent("Practise these measures", value: title)
                    }
                    .accessibilityIdentifier("\(identifierPrefix)PractiseMeasures")
                }
            } header: {
                Text("Most mistakes")
            } footer: {
                if let footer {
                    Text(footer)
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
