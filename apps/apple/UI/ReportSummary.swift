import Practice
import SwiftUI

/// The top of a report (docs/ux.md Navigation, "Report"): the stars, the best-ever note, the time and the
/// accuracy. The rest of the report follows below it.
struct ReportSummarySection: View {
    let stars: Int
    /// How the stars compare with the profile's best for the piece; `nil` when the practice was not saved.
    let best: ReportBest?
    let elapsedMs: Int64
    let accuracy: Double

    var body: some View {
        SwiftUI.Section {
            VStack(spacing: 12) {
                StarsView(count: stars, size: 34, animated: true)
                    .accessibilityIdentifier("reportStars")
                if let best {
                    bestNote(best)
                }
                HStack(spacing: 0) {
                    metric("Time", Duration.milliseconds(elapsedMs).formatted(.time(pattern: .minuteSecond)))
                        .accessibilityIdentifier("reportTime")
                    Divider().frame(height: 36)
                    metric("Accuracy", accuracy.formatted(.percent.precision(.fractionLength(0))))
                        .accessibilityIdentifier("reportAccuracy")
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private func bestNote(_ best: ReportBest) -> some View {
        VStack(spacing: 4) {
            if best.isNewBest {
                Text("New best")
                    .font(.headline)
                    .foregroundStyle(Style.accent)
                    .accessibilityIdentifier("newBest")
            }
            Text(note(best))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("reportBestNote")
        }
    }

    private func note(_ best: ReportBest) -> String {
        switch best.kind {
        case .first:
            String(localized: "Your first practice of this piece.")
        case .newBest where best.previousBest == 0:
            String(localized: "Your first stars for this piece.")
        case .newBest:
            String(localized: "Your best before was \(best.previousBest) of \(Stars.max) stars.")
        case .matched:
            String(localized: "Equals your best of \(best.best) of \(Stars.max) stars.")
        case .below:
            String(localized: "Your best is \(best.best) of \(Stars.max) stars.")
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
