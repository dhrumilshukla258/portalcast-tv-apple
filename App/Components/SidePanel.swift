import PortalCastCore
import SwiftUI

/// The panel along the right edge: subtitles and audio, and Filters (Android:
/// ui/components/SidePanel.kt). It is presented over the page, so the remote stays inside.
struct SidePanel<Content: View>: View {
    let title: String
    var subtitle: String?
    let width: Double
    let onClose: () -> Void
    @ViewBuilder let content: Content
    @State private var isIn = false

    var body: some View {
        let palette = Theme.current.palette
        let ground = Color(palette.background)
        let shape = UnevenRoundedRectangle(topLeadingRadius: Layout.points(16), bottomLeadingRadius: Layout.points(16))
        HStack(spacing: 0) {
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: ground.opacity(0.35), location: 0.55), .init(color: ground.opacity(0.78), location: 1)],
                startPoint: .leading, endPoint: .trailing
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.app(.headlineSmall, .semibold)).foregroundStyle(Color(palette.text))
                    .padding(.leading, Layout.points(12))
                if let subtitle {
                    Text(subtitle)
                        .font(.app(.bodyMedium)).foregroundStyle(Color(palette.textMuted)).lineLimit(1)
                        .padding(.leading, Layout.points(12)).padding(.top, Layout.points(2))
                }
                Color.white.opacity(0.06).frame(height: Layout.points(1))
                    .padding(.horizontal, Layout.points(12)).padding(.top, Layout.points(14)).padding(.bottom, Layout.points(8))
                content
                Spacer(minLength: 0)
            }
            .padding(.leading, Layout.points(24))
            .padding(.trailing, Layout.points(32))
            .padding(.top, Layout.points(24))
            .padding(.bottom, Layout.points(16))
            .frame(width: Layout.points(width), alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(LinearGradient(colors: [Color(palette.panelTop), Color(palette.panelMid), ground], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(alignment: .leading) {
                LinearGradient(colors: [.clear, Color(FixedColor.glassBorder), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(width: Layout.points(1))
            }
            .offset(x: isIn ? 0 : Layout.points(48))
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.easeOut(duration: 0.24)) { isIn = true } }
        .onExitCommand(perform: onClose)
    }
}

/// A small heading in a panel.
struct PanelSection: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.app(.labelMedium, .semibold))
            .kerning(Layout.points(1.4))
            .foregroundStyle(Color(Theme.current.palette.textMuted))
            .padding(.leading, Layout.points(12)).padding(.top, Layout.points(18)).padding(.bottom, Layout.points(6))
    }
}

/// One choice: a check when it is chosen, a muted line under the label, a value on the right.
/// With focus it turns light with dark text.
struct PanelRow: View {
    let label: String
    var detail: String?
    var value: String?
    /// A value that was chosen stands out.
    var isValueSet = false
    var isSelected = false
    /// In the check's place.
    var symbol: String?
    /// OK leads on to more.
    var leadsOn = false
    let onPress: () -> Void

    var body: some View {
        Button(action: onPress) {
            HStack(spacing: Layout.points(12)) {
                Image(systemName: symbol ?? "checkmark").font(.system(size: Layout.points(15), weight: .semibold))
                    .opacity(isSelected || symbol != nil ? 1 : 0)
                    .frame(width: Layout.points(20))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.app(.titleMedium, .semibold)).lineLimit(1)
                    if let detail { Text(detail).font(.app(.bodyMedium)).opacity(0.72).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if let value {
                    Text(value).font(.app(.bodyLarge, isValueSet ? .semibold : .regular)).opacity(isValueSet ? 1 : 0.7).lineLimit(1)
                        .frame(width: width(of: value), alignment: .trailing)
                }
                if leadsOn { Text("›").font(.app(.titleMedium)).opacity(0.7) }
            }
            .padding(.horizontal, Layout.points(14))
            .padding(.vertical, Layout.points(8))
            .frame(maxWidth: .infinity, minHeight: Layout.points(54), alignment: .leading)
        }
        .buttonStyle(PanelRowStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The label gets what the value leaves; a long value ends at 180 dp.
    private func width(of value: String) -> CGFloat {
        let text = (value as NSString).size(withAttributes: [.font: UIFont.app(.bodyLarge, isValueSet ? .semibold : .regular)])
        return min(text.width.rounded(.up) + 1, Layout.points(180))
    }
}

private struct PanelRowStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View { Look(isSelected: isSelected, label: configuration.label) }

    private struct Look: View {
        let isSelected: Bool
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let palette = Theme.current.palette
            label
                .foregroundStyle(Color(isFocused ? palette.background : palette.text))
                .background(
                    isFocused ? Color(palette.text) : Color.white.opacity(isSelected ? 0.06 : 0),
                    in: RoundedRectangle(cornerRadius: Layout.points(10))
                )
                .scaleEffect(isFocused ? 1.02 : 1)
                .animation(.easeOut(duration: Design.focusTime), value: isFocused)
        }
    }
}
