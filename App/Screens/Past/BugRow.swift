import MothCore
import SwiftUI

/// One bug in a list.
struct BugRow: View {
    var bug: Bug
    var showsApp = true
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // Large type gets the whole width: the picture goes, the date and icon move under the words.
        let large = type.isAccessibilitySize
        HStack(spacing: 14) {
            if !large { BugThumb(bug: bug) }
            VStack(alignment: .leading, spacing: 4) {
                BugTitle(bug).font(.headline)
                if let line = bug.underline {
                    Text(verbatim: line)
                        .font(.subheadline)
                        .foregroundStyle(Color.quiet)
                        .lineLimit(large ? nil : 2)
                        .multilineTextAlignment(.leading)
                }
                if large {
                    HStack(spacing: 12) { side }.padding(.top, 4)
                }
            }
            if !large { VStack(alignment: .trailing, spacing: 9) { side } }
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var side: some View {
        Text(verbatim: bug.recordedAt.day).font(.footnote).foregroundStyle(Color.quiet).fixedSize()
        if showsApp { AppIcon(app: bug.app, size: 28) }
    }
}

/// A small picture for a list. It comes from the phone and never fetches a video just to show itself.
struct BugThumb: View {
    var bug: Bug
    var size = CGSize(width: 58, height: 76)
    @State private var still: Still?

    var body: some View {
        Color.white.opacity(0.08)
            .overlay(alignment: .top) {
                if let still {
                    let height = size.width * still.image.size.height / max(1, still.image.size.width)
                    Image(uiImage: still.image)
                        .resizable()
                        .frame(width: size.width, height: height)
                        .offset(y: min(0, max(size.height * 0.45 - still.focus * height, size.height - height)))
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            // Again once the picture has been made.
            .task(id: Stills.shared[bug] == nil) { still = await Stills.shared.thumb(bug) }
            .accessibilityHidden(true)
    }
}
