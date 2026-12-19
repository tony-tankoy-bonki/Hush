import SwiftUI
import UIKit

/// Hush's loading moon (tony picked "moon turns to a dot", 19 Dec): an indigo
/// crescent (lighter in dark mode, so it shows on black) that slowly turns,
/// fills in and shrinks to a small dot, then grows back into the crescent,
/// about every 1.8s.
///
/// Cheap on purpose: the disc is drawn once into a bitmap, the crescent is a
/// shape mask over it, and all the motion (the mask's cut-out sliding away,
/// scale and turn) is Core Animation that runs in the render server, so the
/// app does no per-frame work, no layout and no blur or shadow.
/// With Reduce Motion on, the crescent keeps its shape and size and only fades
/// gently.
struct MoonLoader: UIViewRepresentable {
    var size: CGFloat = 42

    func makeUIView(context: Context) -> MoonLoaderView { MoonLoaderView(pointSize: size) }
    func updateUIView(_ view: MoonLoaderView, context: Context) {}
}

final class MoonLoaderView: UIView {
    static let cycle: CFTimeInterval = 1.8
    /// How small the dot gets, as a share of the moon's size.
    static let dotScale = 0.28
    static let reduceMotionOpacity = 0.7
    /// The crescent's cut-out: a circle the size of the disc, moved this far
    /// (as a share of the disc's size) right and up.
    static let cutOffset = CGPoint(x: 0.33, y: -0.25)
    private static let animationKey = "hush.moon"
    private static let maskKey = "hush.moon.mask"
    private let imageView = UIImageView()
    private let cutMask = CAShapeLayer()
    private var observers: [NSObjectProtocol] = []
    private var pointSize: CGFloat = 42

    init(pointSize: CGFloat) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        self.pointSize = pointSize
        imageView.image = Self.discImage(diameter: pointSize, dark: traitCollection.userInterfaceStyle == .dark)
        imageView.contentMode = .center
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: pointSize),
            imageView.heightAnchor.constraint(equalToConstant: pointSize),
        ])
        let side = CGRect(x: 0, y: 0, width: pointSize, height: pointSize)
        cutMask.frame = side
        cutMask.fillRule = .evenOdd
        cutMask.path = Self.crescentPath(diameter: pointSize, cut: Self.cutOffset)
        imageView.layer.mask = cutMask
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

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard previous?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        imageView.image = Self.discImage(diameter: pointSize, dark: traitCollection.userInterfaceStyle == .dark)
    }

    override var intrinsicContentSize: CGSize { CGSize(width: pointSize, height: pointSize) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    private func restart() {
        imageView.layer.removeAnimation(forKey: Self.animationKey)
        cutMask.removeAnimation(forKey: Self.maskKey)
        guard window != nil else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        imageView.layer.add(Self.animation(reduceMotion: reduce), forKey: Self.animationKey)
        if let fill = Self.maskAnimation(diameter: pointSize, reduceMotion: reduce) {
            cutMask.add(fill, forKey: Self.maskKey)
        }
    }

    /// The moon's turn and shrink: a full turn per cycle while it shrinks to a
    /// dot at the half-way point and grows back, easing in and out.
    /// Reduce Motion: no turning or change in size, only a gentle fade.
    static func animation(reduceMotion: Bool) -> CAAnimation {
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.55, 1)
        func keyframes(_ keyPath: String, _ values: [Double]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: keyPath)
            a.values = values
            a.keyTimes = [0, 0.5, 1]
            a.timingFunctions = [ease, ease]
            return a
        }
        let group = CAAnimationGroup()
        if reduceMotion {
            group.animations = [keyframes("opacity", [reduceMotionOpacity, 1.0, reduceMotionOpacity])]
            group.duration = 2.4
        } else {
            group.animations = [keyframes("transform.scale", [1.0, dotScale, 1.0]),
                                keyframes("transform.rotation.z", [0, Double.pi, 2 * Double.pi])]
            group.duration = cycle
        }
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        return group
    }

    /// The crescent filling in: the cut-out slides off the disc (so it becomes
    /// a full dot) and back, in step with the shrink. None with Reduce Motion.
    static func maskAnimation(diameter: CGFloat, reduceMotion: Bool) -> CAAnimation? {
        guard !reduceMotion else { return nil }
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.55, 1)
        let a = CAKeyframeAnimation(keyPath: "path")
        let away = CGPoint(x: 1.05, y: -1.05)
        a.values = [crescentPath(diameter: diameter, cut: cutOffset),
                    crescentPath(diameter: diameter, cut: away),
                    crescentPath(diameter: diameter, cut: cutOffset)]
        a.keyTimes = [0, 0.5, 1]
        a.timingFunctions = [ease, ease]
        a.duration = cycle
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        return a
    }

    /// The mask: the disc minus a same-size circle moved by `cut` (shares of
    /// the size). Even-odd fill, so the overlap is cut out. Always one square
    /// and one circle, so Core Animation can blend between any two.
    static func crescentPath(diameter d: CGFloat, cut: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: 0, y: 0, width: d, height: d))
        path.addEllipse(in: CGRect(x: cut.x * d, y: cut.y * d, width: d, height: d))
        return path
    }

    /// A round disc filled with Hush's flat indigo gradient (#6C6AE6 to
    /// #504ACC, top to bottom), drawn once; the mask makes it a crescent.
    /// In dark mode a lighter one (#B8B6F7 to #A5A3F3, Hush's dark tint),
    /// because dark indigo on black was nearly invisible.
    static func discImage(diameter: CGFloat, dark: Bool = false) -> UIImage? {
        let size = CGSize(width: diameter, height: diameter)
        let (top, bottom) = colors(dark: dark)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.addEllipse(in: CGRect(origin: .zero, size: size))
            cg.clip()
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: [top.cgColor, bottom.cgColor] as CFArray,
                                            locations: [0, 1]) else { return }
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    private static func colors(dark: Bool) -> (UIColor, UIColor) {
        let top = dark ? UIColor(red: 0xB8 / 255, green: 0xB6 / 255, blue: 0xF7 / 255, alpha: 1)
                       : UIColor(red: 0x6C / 255, green: 0x6A / 255, blue: 0xE6 / 255, alpha: 1)
        let bottom = dark ? UIColor(red: 0xA5 / 255, green: 0xA3 / 255, blue: 0xF3 / 255, alpha: 1)
                          : UIColor(red: 0x50 / 255, green: 0x4A / 255, blue: 0xCC / 255, alpha: 1)
        return (top, bottom)
    }

    /// The moon symbol in the same gradient, as a still picture (used by the
    /// "Posted" screen).
    static func moonImage(pointSize: CGFloat, dark: Bool = false) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        guard let symbol = UIImage(systemName: "moon.fill", withConfiguration: config)?
            .withTintColor(.black, renderingMode: .alwaysOriginal) else { return nil }
        let size = symbol.size
        let (top, bottom) = colors(dark: dark)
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
/// the app's background with the moon in the middle. Appears at once and
/// fades out (0.25s) once the page has real content (see LoadTracker).
struct MoonLoadingOverlay: View {
    @ObservedObject var controller: WebController

    var body: some View {
        ZStack {
            if controller.isLoading {
                ZStack {
                    Color(uiColor: .systemBackground)
                    MoonLoader()
                        .frame(width: 80, height: 80)
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: LoadTracker.fade), value: controller.isLoading)
    }
}
