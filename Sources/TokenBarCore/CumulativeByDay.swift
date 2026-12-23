import Foundation

/// The running totals at the end of one calendar day: everything spent and
/// every token used from the start of the range up to and including `date`.
public struct CumulativePoint: Equatable, Sendable {
    public let date: String
    /// Running totals through the end of `date`.
    public let cost: Double
    public let tokens: Int64
    /// That day's own spending and tokens (zero on a day with no activity).
    public let dayCost: Double
    public let dayTokens: Int64
}

extension UsageStats {
    /// One point per calendar day from `dateRange.start` to `dateRange.end`,
    /// inactive days included, so a slider over the list moves through time
    /// at an even pace. It covers the same clients and year as `totalCost`
    /// and `totalTokens`, and its last point equals them.
    ///
    /// The stats hold one total per day, so each point is exact at the end of
    /// its day; nothing finer than a day is available.
    public var cumulativeByDay: [CumulativePoint] {
        let days: [String]
        if let start = ISODay(dateRange.start), let end = ISODay(dateRange.end), start.number <= end.number {
            days = (start.number...end.number).map { ISODay(number: $0).iso }
        } else {
            days = perDay.map(\.date).sorted()
        }
        // A range that does not cover every active day (it should) would drop
        // their totals; fold any such day in on its own date instead.
        let all = Set(days).union(perDay.map(\.date)).sorted()
        var cost = 0.0
        var tokens: Int64 = 0
        return all.map { date in
            let day = perDayMap[date]
            cost += day?.cost ?? 0
            tokens = tokens.saturatingAdding(day?.tokens ?? 0)
            return CumulativePoint(
                date: date, cost: cost, tokens: tokens,
                dayCost: day?.cost ?? 0, dayTokens: day?.tokens ?? 0)
        }
    }
}

/// Where a typed running total was reached in `UsageStats.cumulativeByDay`:
/// "when the total reached $11,451.40, how many tokens had I used?"
///
/// The points are day-end totals, so the answer is exact at the end of a day
/// and an estimate inside one. `index` is the first day whose running cost
/// reaches the target, `costBefore`/`tokensBefore` the running totals at the
/// end of the day before it, and `estimatedTokens` places the target inside
/// the day by assuming its tokens and cost came in at the same pace.
public struct CumulativeLookup: Equatable, Sendable {
    public let target: Double
    public let index: Int
    public let point: CumulativePoint
    public let costBefore: Double
    public let tokensBefore: Int64
    public let estimatedTokens: Int64

    /// Within half a cent of the end of the day, where the running total is
    /// known rather than estimated.
    public var isDayEnd: Bool { abs(target - point.cost) < Self.centTolerance }

    /// Half a cent: a target typed from a total shown rounded to cents still
    /// matches it.
    public static let centTolerance = 0.005

    /// Nil for a negative or non-finite target, or one above the last point
    /// (not reached yet).
    public static func find(_ target: Double, in points: [CumulativePoint]) -> CumulativeLookup? {
        guard target.isFinite, target >= 0, let last = points.last,
              target <= last.cost + centTolerance
        else { return nil }
        for (index, point) in points.enumerated() where point.cost + centTolerance >= target {
            let before = index > 0 ? points[index - 1] : nil
            let costBefore = before?.cost ?? 0
            let tokensBefore = before?.tokens ?? 0
            // Share of the day's spending needed to reach the target; a day
            // with no cost has no share to split, so the target sits at its end.
            let share = point.dayCost > 0 ? min(max((target - costBefore) / point.dayCost, 0), 1) : 1
            let estimated = tokensBefore.saturatingAdding(Int64((Double(point.dayTokens) * share).rounded()))
            return CumulativeLookup(
                target: target, index: index, point: point,
                costBefore: costBefore, tokensBefore: tokensBefore,
                estimatedTokens: min(estimated, point.tokens))
        }
        return nil
    }

    /// A typed dollar amount: "$11,451.40", "11451.4" and " 11 451.40 " all
    /// read as 11451.4. Nil for anything else.
    public static func parseDollars(_ text: String) -> Double? {
        let cleaned = text.filter { !"$, \u{00A0}".contains($0) }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}
