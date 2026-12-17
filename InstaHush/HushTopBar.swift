import SwiftUI

/// Hush's own slim bar above Instagram: logo and name on the left, settings on the right.
struct HushTopBar: View {
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image("AppIconPreview")
                .resizable()
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
            Text("Hush")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Button(action: onSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.hush)
                    .frame(width: 44, height: 44) // full-size tap target
            }
            .accessibilityLabel("Hush settings")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }
}
