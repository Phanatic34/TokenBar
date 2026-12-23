import SwiftUI
import TokenBarCore

/// The Token Usage card's lookback controls: a box to type a running total
/// and a slider over the days. Typing a total moves the slider to the day it
/// was reached; dragging the slider clears the box. The Total and Tokens
/// cells above (`TokenUsageRow(asOf:lookup:)`) show the result, and the
/// card owns the state so both read the same day.
///
/// Every point is a day-end total from the card's own `UsageStats`, so it
/// covers the same clients and year as the Total cell, and the slider's right
/// end is that cell's value.
struct CumulativeLookbackControls: View {
    let points: [CumulativePoint]
    /// The day shown: the typed total's day, else the slider's.
    let index: Int
    @Binding var text: String
    let lookup: CumulativeLookup?
    /// The user dragged the slider to this day.
    let onDrag: (Int) -> Void

    var body: some View {
        if let last = points.last, points.count > 1 {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("Go to total".localized)
                        .font(.caption)
                    TextField(Format.usd(points[index].cost), text: $text)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(.caption.monospacedDigit())
                        .frame(width: 110)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Text(Format.mmdd(points[0].date))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiaryAdaptive)
                    // No `step:`: on macOS a stepped Slider draws a tick per
                    // step, which at one per day merges into a dotted rule.
                    // The binding rounds instead, so the knob still lands on
                    // whole days.
                    Slider(
                        value: Binding(
                            get: { Double(index) },
                            set: { onDrag(Int($0.rounded())) }),
                        in: 0...Double(points.count - 1))
                        .controlSize(.small)
                        .accessibilityLabel("Look back".localized)
                        .accessibilityValue(Format.monthDay(points[index].date))
                    Text(Format.mmdd(last.date))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiaryAdaptive)
                }
                message(total: last.cost)
            }
        }
    }

    @ViewBuilder private func message(total: Double) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let lookup {
            if lookup.isDayEnd {
                line("Exact: the running total at the end of %@.".localized(Format.monthDay(lookup.point.date)))
            } else {
                line("Reached during %@. The token count is an estimate that assumes that day's tokens came in at the same pace as its cost."
                    .localized(Format.monthDay(lookup.point.date)))
                line("End of the day before: %@ · %@ tokens".localized(
                    Format.usd(lookup.costBefore), Format.exactTokens(lookup.tokensBefore)))
                line("End of %@: %@ · %@ tokens".localized(
                    Format.monthDay(lookup.point.date), Format.usd(lookup.point.cost),
                    Format.exactTokens(lookup.point.tokens)))
            }
        } else if trimmed.isEmpty {
            line("Drag through the days, or type a total to jump to the day it was reached.".localized)
        } else if let typed = CumulativeLookup.parseDollars(trimmed) {
            line(typed < 0
                ? "Type an amount of $0 or more.".localized
                : "Not reached yet: the total so far is %@.".localized(Format.usd(total)))
        } else {
            line("Type a dollar amount, for example 11451.40.".localized)
        }
    }

    private func line(_ string: String) -> some View {
        Text(string)
            .font(.caption2)
            .foregroundStyle(.secondaryAdaptive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
