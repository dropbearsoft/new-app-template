import SwiftUI

// Liquid Glass styling with fallbacks.
//
// The deployment targets are iOS 17 / macOS 14, but the glass APIs only exist
// on iOS 26 / macOS 26, so every use is gated with `#available` and falls back
// to the pre-26 look. The system adapts glass to Reduce Transparency and
// Increase Contrast automatically, so no extra accessibility handling is needed.

extension View {
    /// Rounded card background: Liquid Glass on iOS / macOS 26 and later, a
    /// flat `.quaternary` fill on earlier releases.
    ///
    /// - Parameter cornerRadius: Corner radius of the card shape in points.
    @ViewBuilder
    func cardBackground(cornerRadius: CGFloat = 12) -> some View {
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.quaternary, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    /// Primary-action button style: `.glassProminent` on iOS / macOS 26 and
    /// later, `.borderedProminent` on earlier releases.
    @ViewBuilder
    func primaryButtonStyle() -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// Secondary-action button style: `.glass` on iOS / macOS 26 and later,
    /// `.bordered` on earlier releases.
    @ViewBuilder
    func secondaryButtonStyle() -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

/// Groups nearby glass controls so iOS / macOS 26 renders them as one glass
/// layer (shared sampling and blending, and morphing as buttons appear or
/// disappear). On earlier releases the content is shown unchanged.
struct GlassGroup<Content: View>: View {
    /// Spacing within which glass shapes blend into each other, in points.
    let spacing: CGFloat
    /// The controls to group.
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}
