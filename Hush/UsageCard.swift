import SwiftUI

/// A small, calm card for Settings: seven bars, one line, nothing to act on.
struct UsageCard: View {
    @ObservedObject var tracker: UsageTracker = .shared
    @ObservedObject var supporter: SupporterStore = .shared

    private let chartHeight: CGFloat = 64
    private let barWidth: CGFloat = 18
    private let dot: CGFloat = 6
    /// Bars are scaled to at least this much, so a few minutes never looks like a lot.
    private let minScale: TimeInterval = 30 * 60

    var body: some View {
        // Reading `revision` keeps the card fresh as time is counted.
        let _ = tracker.revision
        let days = tracker.lastSevenDays()
        let peak = max(days.map(\.seconds).max() ?? 0, minScale)
        VStack(alignment: .leading, spacing: 12) {
            Text("This week in Hush")
                .font(.subheadline.weight(.semibold))
            HStack(alignment: .top, spacing: 0) {
                ForEach(days.indices, id: \.self) { i in
                    column(days[i], peak: peak)
                }
            }
            Text(tracker.summaryLine)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if supporter.isSupporter {
                // Supporter extra: a longer, gentle look back. Just a number, no goal.
                Text("Last 4 weeks \(UsageTracker.format(tracker.seconds(lastDays: 28)).lowercasedIfShort) · about \(UsageTracker.format(tracker.seconds(lastDays: 28) / 28).lowercasedIfShort) a day")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("Only on this iPhone. Hush never sends this anywhere.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenSummary(days, week: tracker.weekSeconds)
            + (supporter.isSupporter ? " Last 4 weeks, \(UsageTracker.format(tracker.seconds(lastDays: 28)))." : ""))
        .onAppear { tracker.tick() }
    }

    /// One equal-width column: bar sitting on a shared baseline, initial centred below.
    private func column(_ day: UsageTracker.Day, peak: TimeInterval) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                Color.clear
                bar(day, peak: peak)
            }
            .frame(height: chartHeight)
            Text(day.initial)
                .font(.caption2.weight(day.isToday ? .semibold : .regular))
                .foregroundStyle(day.isToday ? Color.primary : Color.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func bar(_ day: UsageTracker.Day, peak: TimeInterval) -> some View {
        let fill = day.isToday ? Color.hush : Color.hush.opacity(0.35)
        if day.seconds <= 0 {
            Circle().fill(fill).frame(width: dot, height: dot)
        } else {
            let h = max(dot, chartHeight * CGFloat(day.seconds / peak))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(fill)
                .frame(width: barWidth, height: h)
        }
    }

    static func spokenSummary(_ days: [UsageTracker.Day], week: TimeInterval) -> String {
        let parts = days.map { d in
            "\(d.isToday ? "Today" : d.name), \(d.seconds < 60 ? "none" : UsageTracker.format(d.seconds))"
        }
        return "This week in Hush, \(UsageTracker.format(week)). " + parts.joined(separator: ". ")
            + ". Only on this iPhone."
    }
}

private extension String {
    /// "Less than a minute" reads better mid-sentence in lower case.
    var lowercasedIfShort: String { self == "Less than a minute" ? "less than a minute" : self }
}
