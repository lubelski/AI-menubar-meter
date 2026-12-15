import AIMeterCore
import Charts
import SwiftUI

/// The window that shows a spend account's amount for each recent day, as a bar chart.
/// It reads the account's latest reading, so it follows each refresh while it's open.
struct SpendHistoryView: View {
    let store: UsageStore
    let accountID: Account.ID?

    static let windowID = "spend-history"

    var body: some View {
        Group {
            if let state = accountID.flatMap(store.state(for:)), let spend = state.spend, !spend.daily.isEmpty {
                SpendHistoryChart(account: state.account, spend: spend)
            } else {
                ContentUnavailableView("No history yet", systemImage: "chart.bar",
                                       description: Text("The daily amounts appear after AI Meter reads Claude Code's logs."))
                    .frame(width: 520, height: 320)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct SpendHistoryChart: View {
    let account: Account
    let spend: Spend

    @State private var hovered: Date?

    private var days: [DailySpend] { spend.daily }
    private var total: Double { days.map(\.dollars).reduce(0, +) }
    private var today: Date? { days.last?.day }

    /// The day under the pointer, or today when the pointer is elsewhere.
    private var shown: DailySpend? {
        let target = hovered.map { Calendar.current.startOfDay(for: $0) } ?? today
        return days.first { $0.day == target }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            summary
            chart
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 520)
    }

    /// The day in focus on the left, the totals on the right. The same layout whatever the
    /// pointer does, so only the numbers change.
    private var summary: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(shown.map { label(for: $0.day) } ?? "Today")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text((shown?.dollars ?? 0).formatted(.currency(code: "USD")))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
            }
            Spacer()
            HStack(spacing: 20) {
                figure("\(days.count) days", total)
                figure("Daily average", total / Double(max(days.count, 1)))
                figure("This month", spend.monthToDate)
            }
        }
    }

    private func figure(_ title: String, _ dollars: Double) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(dollars.formatted(.currency(code: "USD").precision(.fractionLength(0))))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
        }
    }

    private var chart: some View {
        Chart(days) { day in
            BarMark(
                x: .value("Day", day.day, unit: .day),
                y: .value("Spend", day.dollars)
            )
            .foregroundStyle(day.day == today ? Color.accentColor : Color.secondary.opacity(0.55))
            // While the pointer is over the chart, the other bars dim.
            .opacity(hovered == nil || shown?.day == day.day ? 1 : 0.6)
        }
        .chartXSelection(value: $hovered)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let dollars = value.as(Double.self) {
                        Text(dollars.formatted(.currency(code: "USD").precision(.fractionLength(0))))
                    }
                }
            }
        }
        .frame(height: 200)
    }

    private func label(for day: Date) -> String {
        if day == today { return "Today" }
        if let today, Calendar.current.date(byAdding: .day, value: -1, to: today) == day { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private var footnote: String {
        var lines = ["Each bar is one day on this Mac's calendar, priced at Anthropic's list prices from Claude Code's logs. Claude Code deletes its logs after 30 days by default, so the oldest days can read as less than was spent."]
        if let discount = account.discountPercent, discount > 0 {
            lines.append("Amounts are after your \(discount.formatted(.number.precision(.fractionLength(0...2))))% discount.")
        }
        return lines.joined(separator: " ")
    }
}
