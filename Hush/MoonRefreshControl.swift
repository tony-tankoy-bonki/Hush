import UIKit

/// Hush's own pull to refresh, "F · Drop and land" (tony picked it from the
/// moon pull-to-refresh canvas, 19 Dec): the system spinner is hidden and the
/// Hush moon takes its place.
///
/// - Pulling: the moon fades in and grows into the gap, and stretches taller
///   the faster you pull (or the further past the line), like a drop of water.
///   Soft taps follow the pull, firmer the further and faster you go.
/// - The refresh line: one firm click and a tiny squash.
/// - Letting go: the moon drops into place, squashes as it lands (a soft
///   landing thump at the same moment) and settles into Hush's breathing
///   loading moon. Then it fades out, the feed slides back up and a light tap
///   marks the landing.
///
/// Cheap on purpose: one small bitmap moon, transforms and Core Animation
/// only, no per-frame drawing. Reduce Motion: no stretch, squash or drop, the
/// moon just fades in and breathes with the gentler fade. Haptics follow the
/// iPhone's System Haptics setting (UIFeedbackGenerator does this itself).
final class MoonRefreshControl: UIRefreshControl {
    /// How far (points) you pull before the moon is full size.
    static let fullPull: CGFloat = 96
    /// The moon's point size, a little smaller than the 42pt loading moon.
    static let moonPointSize: CGFloat = 30
    /// How long the moon breathes after landing before the feed comes back.
    static let holdAfterLanding: TimeInterval = 1.0

    private let holder = UIView()        // position, grow and stretch
    private let moon = UIImageView()     // the drop, the click squash and the breath
    private let tap = UIImpactFeedbackGenerator(style: .soft)
    private let click = UIImpactFeedbackGenerator(style: .rigid)
    private var offsetObservation: NSKeyValueObservation?
    private weak var scrollView: UIScrollView?
    private var lastTickPull: CGFloat = 0
    private var armed = false
    private var landing = false
    private var pending: [DispatchWorkItem] = []
    private var relax: DispatchWorkItem?

    override init() {
        super.init()
        // Hide the system spinner: clear tint, and any of its views are kept
        // invisible in layoutSubviews in case a later iOS ignores the tint.
        tintColor = .clear
        holder.isUserInteractionEnabled = false
        holder.bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        // Stretch grows downward from the top, like a drop hanging.
        holder.layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        moon.contentMode = .center
        moon.frame = holder.bounds
        moon.alpha = 0
        addSubview(holder)
        holder.addSubview(moon)
        refreshImage()
        isAccessibilityElement = false
        addTarget(self, action: #selector(crossedLine), for: .valueChanged)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { pending.forEach { $0.cancel() } }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard previous?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        refreshImage()
    }

    private func refreshImage() {
        moon.image = MoonLoaderView.moonImage(pointSize: Self.moonPointSize,
                                              dark: traitCollection.userInterfaceStyle == .dark)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for v in subviews where v !== holder { v.alpha = 0 }
        bringSubviewToFront(holder)
        update()
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        offsetObservation = nil
        scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(panned(_:)))
        guard let sv = superview as? UIScrollView else { scrollView = nil; return }
        scrollView = sv
        sv.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        offsetObservation = sv.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
            self?.update()
        }
    }

    // MARK: Pulling

    /// Visible gap above the page, in points. UIRefreshControl keeps its own
    /// height equal to the gap while you pull and while it's refreshing.
    private var pull: CGFloat { max(0, bounds.height) }

    private func update() {
        let pull = self.pull
        // Centred in the gap, never closer than 6pt to the top.
        holder.center = CGPoint(x: bounds.midX, y: MoonPull.moonTop(pull: pull))
        guard !landing else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        let dragging = scrollView?.isDragging ?? false
        let velocity = dragging ? abs(scrollView?.panGestureRecognizer.velocity(in: scrollView).y ?? 0) : 0
        let s = MoonPull.scale(pull: pull, velocity: velocity, reduceMotion: reduce)
        holder.transform = CGAffineTransform(scaleX: s.width, y: s.height)
        moon.alpha = MoonPull.opacity(pull: pull)
        guard dragging else { return }
        // Soft taps every few points while pulling, until the line.
        if !armed, abs(pull - lastTickPull) >= MoonPull.tickSpacing {
            lastTickPull = pull
            tap.impactOccurred(intensity: MoonPull.tickStrength(pull: pull, velocity: velocity))
        }
        // Pull speed only reaches the moon while the finger moves: ease the
        // stretch away shortly after it stops.
        relax?.cancel()
        guard !reduce else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.landing else { return }
            let rest = MoonPull.scale(pull: self.pull, velocity: 0, reduceMotion: false)
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.55,
                           initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.holder.transform = CGAffineTransform(scaleX: rest.width, y: rest.height)
            }
        }
        relax = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: item)
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            lastTickPull = pull
            tap.prepare()
            click.prepare()
        case .ended, .cancelled, .failed:
            if armed, !landing { land() }
        default:
            break
        }
    }

    /// UIRefreshControl fires once you pull past its line (while the finger is
    /// still down). The page refresh starts now; the landing waits for the
    /// finger to lift.
    @objc private func crossedLine() {
        armed = true
        click.impactOccurred(intensity: 1)
        if !UIAccessibility.isReduceMotionEnabled {
            moon.layer.add(MoonPull.clickSquash(), forKey: "hush.click")
        }
        if !(scrollView?.isDragging ?? false) { land() }
    }

    // MARK: Letting go

    private func land() {
        landing = true
        relax?.cancel()
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.15) {
            self.holder.transform = .identity
            self.moon.alpha = 1
        }
        moon.layer.removeAllAnimations()
        var breatheAt: TimeInterval = 0
        if reduce {
            later(0) { [weak self] in self?.tap.impactOccurred(intensity: 0.6) }
        } else {
            moon.layer.add(MoonPull.dropAndLand(), forKey: "hush.drop")
            breatheAt = MoonPull.dropDuration
            // The landing thump lands with the squash, then a faint echo.
            later(MoonPull.dropDuration * 0.42) { [weak self] in self?.tap.impactOccurred(intensity: 0.8) }
            later(MoonPull.dropDuration * 0.65) { [weak self] in self?.tap.impactOccurred(intensity: 0.2) }
        }
        later(breatheAt) { [weak self] in
            self?.moon.layer.add(MoonLoaderView.animation(reduceMotion: reduce), forKey: "hush.breathe")
        }
        later(breatheAt + Self.holdAfterLanding) { [weak self] in self?.finish() }
    }

    /// The moon fades and shrinks away, the feed slides back up, and a light
    /// tap marks it landing.
    private func finish() {
        UIView.animate(withDuration: 0.25, animations: {
            self.holder.alpha = 0
            self.holder.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        }, completion: { _ in
            self.endRefreshing()
            self.later(0.35) { [weak self] in self?.tap.impactOccurred(intensity: 0.3) }
            self.later(0.45) { [weak self] in self?.reset() }
        })
    }

    private func reset() {
        pending.removeAll()
        moon.layer.removeAllAnimations()
        moon.alpha = 0
        holder.alpha = 1
        holder.transform = .identity
        armed = false
        landing = false
        update()
    }

    private func later(_ delay: TimeInterval, _ work: @escaping () -> Void) {
        let item = DispatchWorkItem(block: work)
        pending.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

/// The numbers behind the moon pull, kept apart so they can be tested.
enum MoonPull {
    static let tickSpacing: CGFloat = 11
    static let dropDuration: CFTimeInterval = 0.8

    /// Where the moon's top edge sits in a gap `pull` points tall.
    static func moonTop(pull: CGFloat) -> CGFloat { max(6, pull / 2 - 18) }

    /// 0 at rest, 1 once the moon is full size.
    static func progress(pull: CGFloat) -> CGFloat {
        min(1, max(0, pull / MoonRefreshControl.fullPull))
    }

    static func opacity(pull: CGFloat) -> CGFloat { min(1, progress(pull: pull) * 1.5) }

    /// Width and height scale: grows from 55% to full with the pull, and
    /// stretches (taller, narrower) with pull speed in points per second and
    /// with pulling past full size. Capped so it never looks broken.
    /// Reduce Motion: no stretch, no grow.
    static func scale(pull: CGFloat, velocity: CGFloat, reduceMotion: Bool) -> CGSize {
        if reduceMotion { return CGSize(width: 1, height: 1) }
        let p = progress(pull: pull)
        let base = 0.55 + 0.45 * p
        let over = max(0, pull - MoonRefreshControl.fullPull) / 120
        let stretch = min(0.42, abs(velocity) / 1000 * 0.3 + over * 0.3)
        return CGSize(width: base * (1 - stretch * 0.55), height: base * (1 + stretch))
    }

    /// Strength (0...1) of one soft tap while pulling: firmer the further and
    /// the faster you pull.
    static func tickStrength(pull: CGFloat, velocity: CGFloat) -> CGFloat {
        min(1, 0.15 + 0.45 * progress(pull: pull) + min(0.4, abs(velocity) / 1000 * 0.35))
    }

    /// The tiny squash at the refresh line.
    static func clickSquash() -> CAAnimation {
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [CATransform3DIdentity, squash(1.18, 0.84, 0), squash(0.95, 1.05, 0), CATransform3DIdentity]
            .map { NSValue(caTransform3D: $0) }
        a.keyTimes = [0, 0.35, 0.7, 1]
        a.duration = 0.32
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return a
    }

    /// Drop and land: falls from a little above, stretched like a drop,
    /// squashes flat as it lands, gives a small bounce and settles.
    static func dropAndLand() -> CAAnimation {
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [squash(0.86, 1.16, -26), squash(1.26, 0.76, 0), squash(0.93, 1.07, -3),
                    squash(1.03, 0.97, 0), CATransform3DIdentity]
            .map { NSValue(caTransform3D: $0) }
        a.keyTimes = [0, 0.42, 0.62, 0.8, 1]
        let ease = CAMediaTimingFunction(controlPoints: 0.3, 0.7, 0.3, 1)
        a.timingFunctions = [CAMediaTimingFunction(name: .easeIn), ease, ease, ease]
        a.duration = dropDuration
        return a
    }

    private static func squash(_ x: CGFloat, _ y: CGFloat, _ dy: CGFloat) -> CATransform3D {
        CATransform3DScale(CATransform3DMakeTranslation(0, dy, 0), x, y, 1)
    }
}
