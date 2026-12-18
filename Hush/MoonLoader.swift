import SwiftUI
import UIKit

/// Hush's loading moon: an indigo crescent that spins, twirls down into a
/// small dot and grows back into the moon, about every 1.6s.
///
/// Cheap on purpose: the moon is drawn once into a bitmap, and the motion is a
/// Core Animation transform (rotation, scale, opacity) that runs in the render
/// server, so the app does no per-frame work, no layout and no blur or shadow.
/// With Reduce Motion on, the moon stays still and only pulses gently.
struct MoonLoader: UIViewRepresentable {
    var size: CGFloat = 34

    func makeUIView(context: Context) -> MoonLoaderView { MoonLoaderView(pointSize: size) }
    func updateUIView(_ view: MoonLoaderView, context: Context) {}
}

final class MoonLoaderView: UIView {
    static let cycle: CFTimeInterval = 1.6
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

    /// One loop. Spinning eases in and out, so the moon turns fastest while it
    /// is a dot (the twirl) and slows as it grows back into a crescent.
    static func animation(reduceMotion: Bool) -> CAAnimation {
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        let group = CAAnimationGroup()
        if reduceMotion {
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [1.0, 0.45, 1.0]
            pulse.keyTimes = [0, 0.5, 1]
            pulse.timingFunctions = [ease, ease]
            group.animations = [pulse]
        } else {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.timingFunction = ease
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [1.0, 0.16, 1.0]
            scale.keyTimes = [0, 0.5, 1]
            scale.timingFunctions = [ease, ease]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1.0, 0.75, 1.0]
            fade.keyTimes = [0, 0.5, 1]
            fade.timingFunctions = [ease, ease]
            group.animations = [spin, scale, fade]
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
/// the app's background with the moon in the middle. Appears at once and goes
/// away in a blink (0.12s) as soon as the page is there.
struct MoonLoadingOverlay: View {
    @ObservedObject var controller: WebController

    var body: some View {
        ZStack {
            if controller.isLoading {
                ZStack {
                    Color(uiColor: .systemBackground)
                    MoonLoader()
                        .frame(width: 64, height: 64)
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.12), value: controller.isLoading)
    }
}
