import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Counts how long Hush is open, per local calendar day, on this device only.
/// Nothing here is ever sent anywhere and nothing is read from Instagram.
/// Gentle by design: it only counts and shows. A daily limit could later read
/// `todaySeconds` without changing anything in here.
final class UsageTracker: ObservableObject {
    /// The app's tracker also copies its numbers to the app group for the widget.
    static let shared = UsageTracker(mirror: AppGroup.defaults)
    /// WidgetKit kind of the "This week in Hush" widget.
    static let widgetKind = "HushWeek"

    static let storageKey = "hush.usage.v1"
    /// Days of history kept.
    static let keepDays = 30
    /// A gap longer than this between two marks is not counted (the app was killed or the clock jumped).
    static let maxGap: TimeInterval = 12 * 3600
    /// One foreground session never counts for more than this.
    static let maxSession: TimeInterval = 6 * 3600
    static let tickInterval: TimeInterval = 60

    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: Calendar
    private let usesTimer: Bool
    /// Where the widget reads from. nil in tests and in the widget itself.
    private let mirror: UserDefaults?

    /// Seconds per day, keyed "yyyy-MM-dd".
    private var days: [String: Double]
    /// When seconds were last added; nil while Hush is not in the foreground.
    private var lastMark: Date?
    private var sessionSeconds: TimeInterval = 0
    private var timer: Timer?

    /// Bumped whenever the numbers change so a view can refresh.
    @Published private(set) var revision = 0

    init(defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current,
         usesTimer: Bool = true,
         mirror: UserDefaults? = nil) {
        self.defaults = defaults
        self.mirror = mirror
        self.now = now
        self.calendar = calendar
        self.usesTimer = usesTimer
        self.days = Self.load(from: defaults)
        prune()
        // So the widget has this week's numbers from the first launch of this version.
        mirror?.set(days, forKey: Self.storageKey)
    }

    // MARK: Foreground tracking

    var isRunning: Bool { lastMark != nil }

    /// Hush became active. Does nothing if already running.
    func start() {
        guard lastMark == nil else { return }
        lastMark = now()
        sessionSeconds = 0
        guard usesTimer else { return }
        let t = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Adds the time since the last mark and saves it. Called every minute while active.
    func tick() {
        guard let mark = lastMark else { return }
        let current = now()
        add(from: mark, to: current)
        lastMark = current
        save()
    }

    /// Time was counted since the widget last redrew.
    private(set) var widgetNeedsReload = false

    /// Hush is inactive (Control Center, a call, the app switcher): stop
    /// counting, without asking the widget to redraw yet.
    func pause() {
        guard lastMark != nil else { return }
        tick()
        lastMark = nil
        timer?.invalidate()
        timer = nil
        widgetNeedsReload = true
    }

    /// Hush went to the background: stop counting and redraw the widget once.
    func stop() {
        pause()
        guard widgetNeedsReload else { return }
        widgetNeedsReload = false
        refreshWidget()
    }

    /// Asks the widget to redraw. Only when leaving the foreground, to stay well
    /// inside WidgetKit's refresh budget.
    private func refreshWidget() {
        guard mirror != nil else { return }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
        #endif
    }

    // MARK: Reading

    struct Day: Equatable {
        let date: Date
        let seconds: TimeInterval
        let isToday: Bool
        /// One letter for the weekday, e.g. "M".
        let initial: String
        /// Full weekday name, for VoiceOver.
        let name: String
    }

    /// Time in Hush today. A daily limit, if ever added, would read this.
    var todaySeconds: TimeInterval { days[key(for: now())] ?? 0 }

    /// The last 7 days, oldest first, ending today. Days without use are present with 0 seconds.
    func lastSevenDays() -> [Day] {
        let today = calendar.startOfDay(for: now())
        return (0..<7).reversed().compactMap { back -> Day? in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let weekday = calendar.component(.weekday, from: date) - 1
            let initials = calendar.veryShortStandaloneWeekdaySymbols
            let names = calendar.standaloneWeekdaySymbols
            return Day(date: date,
                       seconds: days[key(for: date)] ?? 0,
                       isToday: back == 0,
                       initial: initials.indices.contains(weekday) ? initials[weekday] : "",
                       name: names.indices.contains(weekday) ? names[weekday] : "")
        }
    }

    var weekSeconds: TimeInterval { lastSevenDays().reduce(0) { $0 + $1.seconds } }

    /// Days in the kept history with at least a minute in Hush.
    var daysUsed: Int { days.values.filter { $0 >= 60 }.count }

    /// Time in the last `count` days, ending today (a Supporter extra shows 28).
    func seconds(lastDays count: Int) -> TimeInterval {
        let today = calendar.startOfDay(for: now())
        return (0..<max(0, count)).reduce(0) { sum, back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return sum }
            return sum + (days[key(for: date)] ?? 0)
        }
    }

    /// "Less than a minute", "18 min", "2h 10m", "3h".
    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        guard total >= 60 else { return "Less than a minute" }
        let minutes = total / 60
        guard minutes >= 60 else { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// "Today 18 min · This week 2h 10m"
    var summaryLine: String {
        func lower(_ s: String) -> String { s == "Less than a minute" ? "less than a minute" : s }
        return "Today \(lower(Self.format(todaySeconds))) · This week \(lower(Self.format(weekSeconds)))"
    }

    // MARK: Counting

    /// Adds the time between two marks, split at local midnight.
    private func add(from: Date, to: Date) {
        let gap = to.timeIntervalSince(from)
        // Clock went backwards, or the app was away too long to trust: count nothing.
        guard gap > 0, gap <= Self.maxGap else { return }
        var remaining = max(0, Self.maxSession - sessionSeconds)
        var cursor = from
        while cursor < to, remaining > 0 {
            let dayStart = calendar.startOfDay(for: cursor)
            let next = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? to
            let end = min(to, next > cursor ? next : to)
            let part = min(end.timeIntervalSince(cursor), remaining)
            days[key(for: cursor), default: 0] += part
            remaining -= part
            sessionSeconds += part
            cursor = end
        }
    }

    private func prune() {
        let today = calendar.startOfDay(for: now())
        guard let first = calendar.date(byAdding: .day, value: -(Self.keepDays - 1), to: today) else { return }
        let firstKey = key(for: first)
        days = days.filter { $0.key >= firstKey }
    }

    private func save() {
        prune()
        defaults.set(days, forKey: Self.storageKey)
        mirror?.set(days, forKey: Self.storageKey)
        revision += 1
    }

    /// "yyyy-MM-dd" in the local calendar, always with Western digits.
    private func key(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func load(from defaults: UserDefaults) -> [String: Double] {
        guard let raw = defaults.dictionary(forKey: storageKey) else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            guard let n = (v as? NSNumber)?.doubleValue, n.isFinite, n > 0 else { continue }
            out[k] = min(n, 24 * 3600)
        }
        return out
    }
}
