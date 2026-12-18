import SwiftUI
import UIKit

/// Hush's loading moon: an indigo crescent that breathes softly, a slow
/// pulse in size and colour about every 2.4s.
///
/// Cheap on purpose: the moon is drawn once into a bitmap, and the motion is a
/// Core Animation (scale and opacity) that runs in the render server, so the
/// app does no per-frame work, no layout and no blur or shadow.
/// With Reduce Motion on, the moon keeps its size and only fades gently.
struct MoonLoader: UIViewRepresentable {
    var size: CGFloat = 42

    func makeUIView(context: Context) -> MoonLoaderView { MoonLoaderView(pointSize: size) }
    func updateUIView(_ view: MoonLoaderView, context: Context) {}
}

final class MoonLoaderView: UIView {
    static let cycle: CFTimeInterval = 2.4
    static let minScale = 0.92
    static let minOpacity = 0.55
    static let reduceMotionOpacity = 0.7
    private static let animationKey = "hush.moon"
    private let imageView = UIImageView()
    private var observers: [NSObjectProtocol] = []

    init(pointSize: CGFloat) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        imageView.image = Self.moonImage(pointSize: pointSize)
        imageView.contentMode = .center
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "Loading"
        accessibilityTraits = .updatesFrequently
        let center = NotificationCenter.default
        // Core Animation drops running animations when the app goes to the
        // background; start again on return, and when Reduce Motion changes.
        for name in [UIApplication.willEnterForegroundNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.restart()
            })
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }

    override var intrinsicContentSize: CGSize { imageView.image?.size ?? .zero }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    private func restart() {
        let layer = imageView.layer
        layer.removeAnimation(forKey: Self.animationKey)
        guard window != nil else { return }
        layer.add(Self.animation(reduceMotion: UIAccessibility.isReduceMotionEnabled), forKey: Self.animationKey)
    }

    /// One slow breath: the moon swells gently from 92% to full size and from
    /// soft to full colour, then settles back, easing in and out. No turning.
    /// Reduce Motion: no change in size, only a gentler fade.
    static func animation(reduceMotion: Bool) -> CAAnimation {
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        func breathe(_ keyPath: String, from low: Double, to high: Double) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: keyPath)
            a.values = [low, high, low]
            a.keyTimes = [0, 0.5, 1]
            a.timingFunctions = [ease, ease]
            return a
        }
        let group = CAAnimationGroup()
        if reduceMotion {
            group.animations = [breathe("opacity", from: reduceMotionOpacity, to: 1.0)]
        } else {
            group.animations = [breathe("transform.scale", from: minScale, to: 1.0),
                                breathe("opacity", from: minOpacity, to: 1.0)]
        }
        group.duration = cycle
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        return group
    }

    /// The moon symbol filled with Hush's flat indigo gradient (#6C6AE6 to
    /// #504ACC, top to bottom), drawn once.
    static func moonImage(pointSize: CGFloat) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        guard let symbol = UIImage(systemName: "moon.fill", withConfiguration: config)?
            .withTintColor(.black, renderingMode: .alwaysOriginal) else { return nil }
        let size = symbol.size
        let top = UIColor(red: 0x6C / 255, green: 0x6A / 255, blue: 0xE6 / 255, alpha: 1)
        let bottom = UIColor(red: 0x50 / 255, green: 0x4A / 255, blue: 0xCC / 255, alpha: 1)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            symbol.draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            // Keep the symbol's shape, replace its colour with the gradient.
            cg.setBlendMode(.sourceIn)
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: [top.cgColor, bottom.cgColor] as CFArray,
                                            locations: [0, 1]) else { return }
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
}

/// Covers one tab while it has nothing to show yet (see WebController.isLoading):
/// the app's background with the moon in the middle. Once up, it stays at
/// least `minShow` (so it never blinks on and off) and then fades out gently.
struct MoonLoadingOverlay: View {
    static let minShow: TimeInterval = 1.0
    static let fade: TimeInterval = 0.35

    @ObservedObject var controller: WebController
    @State private var visible: Bool
    @State private var shownAt = Date()

    init(controller: WebController) {
        self.controller = controller
        _visible = State(initialValue: controller.isLoading)
    }

    var body: some View {
        ZStack {
            if visible {
                ZStack {
                    Color(uiColor: .systemBackground)
                    MoonLoader()
                        .frame(width: 80, height: 80)
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeInOut(duration: Self.fade), value: visible)
        .onChange(of: controller.isLoading) { loading in
            if loading {
                if !visible { shownAt = Date() }
                visible = true
            } else {
                let wait = max(0, Self.minShow - Date().timeIntervalSince(shownAt))
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    if !controller.isLoading { visible = false }
                }
            }
        }
    }
}
