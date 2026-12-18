import SwiftUI
import WidgetKit

// "This week in Hush": the same on-device numbers as the card in Settings,
// on the Home Screen and Lock Screen. Calm by design: no streaks, no goals,
// nothing to tap except Hush itself.

@main
struct HushWidgets: WidgetBundle {
    var body: some Widget {
        WeekWidget()
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: UsageTracker.widgetKind, provider: WeekProvider()) { entry in
            WeekWidgetView(entry: entry)
        }
        .configurationDisplayName("This week in Hush")
        .description("Your time in Hush this week. Only on this iPhone.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: Data

struct WeekEntry: TimelineEntry {
    let date: Date
    let days: [UsageTracker.Day]
    let week: TimeInterval
    let today: TimeInterval
    /// False when the widget can't see Hush's numbers (no shared app group in this build).
    let available: Bool

    static func read(at date: Date = Date()) -> WeekEntry {
        guard let shared = AppGroup.defaults else {
            return WeekEntry(date: date, days: [], week: 0, today: 0, available: false)
        }
        let tracker = UsageTracker(defaults: shared, now: { date }, usesTimer: false)
        return WeekEntry(date: date, days: tracker.lastSevenDays(), week: tracker.weekSeconds,
                         today: tracker.todaySeconds, available: true)
    }

    /// A believable week for the widget gallery.
    static func sample(at date: Date = Date()) -> WeekEntry {
        let minutes: [Double] = [22, 35, 14, 0, 28, 41, 18]
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let days: [UsageTracker.Day] = minutes.indices.compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i - 6, to: today) else { return nil }
            let weekday = cal.component(.weekday, from: d) - 1
            return UsageTracker.Day(date: d, seconds: minutes[i] * 60, isToday: i == 6,
                                    initial: cal.veryShortStandaloneWeekdaySymbols[weekday],
                                    name: cal.standaloneWeekdaySymbols[weekday])
        }
        let week = days.reduce(0) { $0 + $1.seconds }
        return WeekEntry(date: date, days: days, week: week, today: days.last?.seconds ?? 0, available: true)
    }
}

struct WeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (WeekEntry) -> Void) {
        let real = WeekEntry.read()
        completion(context.isPreview && real.week < 60 ? .sample() : real)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekEntry>) -> Void) {
        // Hush asks for a refresh whenever it closes. Otherwise redraw just after
        // midnight, when "today" moves on.
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [.read()], policy: .after(tomorrow.addingTimeInterval(60))))
    }
}

// MARK: Views

extension Color {
    /// Hush indigo: #5856D6, and #A5A3F3 in dark mode.
    static let hushWidget = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xA5 / 255, green: 0xA3 / 255, blue: 0xF3 / 255, alpha: 1)
            : UIColor(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255, alpha: 1)
    })
}

enum WidgetText {
    /// "2h 10m", "18 min", "None yet".
    static func long(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "None yet" : UsageTracker.format(seconds)
    }
    /// For the small round Lock Screen widget: "2h", "45m", "0m".
    static func short(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds)) / 60
        return minutes >= 60 ? "\(minutes / 60)h" : "\(minutes)m"
    }
    /// "Today 18 min".
    static func today(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "Today, none yet" : "Today \(UsageTracker.format(seconds))"
    }
}

struct WeekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeekEntry

    var body: some View {
        Group {
            if !entry.available {
                unavailable
            } else {
                switch family {
                case .systemMedium: medium
                case .accessoryRectangular: rectangular
                case .accessoryCircular: circular
                case .accessoryInline: inline
                default: small
                }
            }
        }
        .widgetBackground(isAccessory: [.accessoryRectangular, .accessoryCircular, .accessoryInline].contains(family))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        guard entry.available else { return "Open Hush to see your week." }
        return "This week in Hush, \(WidgetText.long(entry.week)). \(WidgetText.today(entry.today))."
    }

    private var moonTitle: some View {
        HStack(spacing: 5) {
            Image(systemName: "moon.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.hushWidget)
            Text("This week")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var bigNumber: some View {
        Text(WidgetText.long(entry.week))
            .font(.system(.title2, design: .rounded).weight(.semibold))
            .minimumScaleFactor(0.7)
            .lineLimit(1)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            moonTitle
            bigNumber.padding(.top, 4)
            Spacer(minLength: 8)
            WeekBars(days: entry.days, height: 34, barWidth: 10, showInitials: false)
            Text(WidgetText.today(entry.today))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var medium: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                moonTitle
                bigNumber.padding(.top, 4)
                Spacer(minLength: 8)
                Text(WidgetText.today(entry.today))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Only on this iPhone")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .frame(maxHeight: .infinity, alignment: .leading)
            WeekBars(days: entry.days, height: 72, barWidth: 14, showInitials: true)
                .frame(maxWidth: .infinity)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Hush", systemImage: "moon.fill")
                .font(.headline)
                .widgetAccentable()
            Text("This week \(WidgetText.long(entry.week))")
                .font(.caption)
            Text(WidgetText.today(entry.today))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .widgetAccentable()
                Text(WidgetText.short(entry.week))
                    .font(.system(.headline, design: .rounded))
                    .minimumScaleFactor(0.6)
            }
        }
    }

    private var inline: some View {
        Label("\(WidgetText.long(entry.week)) this week", systemImage: "moon.fill")
    }

    @ViewBuilder
    private var unavailable: some View {
        if family == .accessoryInline {
            Label("Open Hush", systemImage: "moon.fill")
        } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.fill").widgetAccentable()
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "moon.fill")
                    .foregroundStyle(Color.hushWidget)
                    .widgetAccentable()
                Text("Open Hush to see your week.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// Seven equal columns on one baseline, like the card in Settings.
struct WeekBars: View {
    let days: [UsageTracker.Day]
    let height: CGFloat
    let barWidth: CGFloat
    let showInitials: Bool
    private let dot: CGFloat = 5
    /// Bars scale to at least half an hour, so a few minutes never looks like a lot.
    private let minScale: TimeInterval = 30 * 60

    var body: some View {
        let peak = max(days.map(\.seconds).max() ?? 0, minScale)
        HStack(alignment: .top, spacing: 0) {
            ForEach(days.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        Color.clear
                        bar(days[i], peak: peak)
                    }
                    .frame(height: height)
                    if showInitials {
                        Text(days[i].initial)
                            .font(.system(size: 10, weight: days[i].isToday ? .semibold : .regular))
                            .foregroundStyle(days[i].isToday ? Color.primary : Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func bar(_ day: UsageTracker.Day, peak: TimeInterval) -> some View {
        let fill = day.isToday ? Color.hushWidget : Color.hushWidget.opacity(0.35)
        if day.seconds < 60 {
            Circle().fill(fill).frame(width: dot, height: dot)
        } else {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(fill)
                .frame(width: barWidth, height: max(dot, height * CGFloat(day.seconds / peak)))
        }
    }
}

private extension View {
    /// iOS 17 draws the widget's background and margins itself; iOS 16 needs them by hand.
    @ViewBuilder
    func widgetBackground(isAccessory: Bool) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { Color(UIColor.systemBackground) }
        } else if isAccessory {
            self
        } else {
            padding().background(Color(UIColor.systemBackground))
        }
    }
}
