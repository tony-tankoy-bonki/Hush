import SwiftUI

/// Settings > "Why I made Hush": a short, signed note from the maker.
/// The photo is the MakerPhoto image in Assets; until it's added, a calm
/// indigo monogram stands in so the layout never changes.
enum MakerNote {
    static let name = "Tony"
    static let photoAsset = "MakerPhoto"

    static let paragraphs = [
        "Hi, I’m Tony. I’m 25, and for years Instagram took more from me than it gave. I’d open it to reply to a friend and look up much later, deep in Reels, comparing my life to people I’d never met.",
        "I didn’t want to quit. My friends are there, and so are the messages that matter. I just wanted the endless parts gone.",
        "So I made Hush. No Reels, no Explore, no suggested posts. Just the people you follow, your messages, and a clear moment when you’re caught up.",
        "I hope it gives you some time and attention back, for the people and things you care about.",
    ]

    /// One line for the Supporter page.
    static let supporterLine = "Hush is made by one person, not a company. Thank you for keeping it calm."
}

/// Round maker photo, or a monogram while there's no photo yet.
struct MakerAvatar: View {
    var size: CGFloat = 72

    var body: some View {
        Group {
            if UIImage(named: MakerNote.photoAsset) != nil {
                Image(MakerNote.photoAsset)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.hush.opacity(0.14)
                    Text(String(MakerNote.name.prefix(1)))
                        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.hush)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

struct MakerNoteView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                MakerAvatar(size: 88)
                    .padding(.top, 28)
                Text("Why I made Hush")
                    .font(.title2.weight(.bold))
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(MakerNote.paragraphs, id: \.self) { paragraph in
                        Text(paragraph)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("– \(MakerNote.name)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.hush)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(Color(UIColor.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 22)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Color(UIColor.systemGroupedBackground))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }
}
