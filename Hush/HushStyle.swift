import SwiftUI

extension Color {
    /// Brand indigo #5856D6 in light and dark mode, for filled buttons and badges
    /// with white on them: white text keeps a 5.6:1 contrast (the lighter
    /// dark-mode accent, Color.hush, is too pale for white text).
    static let hushButton = Color(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255)
}

enum HushStyle {
    /// The moon symbol gradient: #6C6AE6 to #504ACC in light mode, the lighter
    /// #B8B6F7 to #A5A3F3 in dark mode (as MoonLoaderView.moonImage draws it).
    static func moonGradient(dark: Bool) -> LinearGradient {
        let colors: [Color] = dark
            ? [Color(red: 0xB8 / 255, green: 0xB6 / 255, blue: 0xF7 / 255),
               Color(red: 0xA5 / 255, green: 0xA3 / 255, blue: 0xF3 / 255)]
            : [Color(red: 0x6C / 255, green: 0x6A / 255, blue: 0xE6 / 255),
               Color(red: 0x50 / 255, green: 0x4A / 255, blue: 0xCC / 255)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

/// Plain buttons that dim while pressed, like system rows. No animation.
struct HushPressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The app icon image with the iOS icon corner (22.5% of its size, continuous)
/// and a hairline edge, so every logo in Hush has the same rounding.
struct HushIcon: View {
    let name: String
    let size: CGFloat
    var borderWidth: CGFloat = 0.5

    static func shape(size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
    }

    var body: some View {
        Image(name)
            .resizable()
            .frame(width: size, height: size)
            .clipShape(Self.shape(size: size))
            .overlay(Self.shape(size: size)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: borderWidth))
    }
}
