import UIKit

/// Light, native taps for Hush's own controls (top bar and tab bar), the same
/// feel as built-in iOS apps. iOS skips them when System Haptics is off.
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let selection = UISelectionFeedbackGenerator()

    /// A button press, e.g. +, heart or settings.
    static func tap() {
        light.impactOccurred()
        light.prepare()
    }

    /// Switching to a different tab.
    static func select() {
        selection.selectionChanged()
        selection.prepare()
    }
}
