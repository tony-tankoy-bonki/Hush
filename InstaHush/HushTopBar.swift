import SwiftUI

/// Hush's own slim bar above Instagram: logo and name on the left, settings on the right.
struct HushTopBar: View {
    /// Matches Instagram's page colour so the bar blends in.
    var background: Color = Color(.systemBackground)
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image("AppIconPreview")
                .resizable()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
            Text("Hush")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Button(action: onSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.hush)
                    .frame(width: 44, height: 44) // full-size tap target
            }
            .accessibilityLabel("Hush settings")
        }
        // Roomier bar: more space at the sides, and a little more below than
        // above so Instagram's header row (Following, +, heart) sits further down.
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .frame(height: 54)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(background.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }
}
