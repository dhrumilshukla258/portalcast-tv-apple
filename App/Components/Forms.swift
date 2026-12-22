import PortalCastCore
import SwiftUI

/// A label over a text field, with a ring while it has focus. OK opens the keyboard.
struct FormField<Field: View>: View {
    let label: String
    let isFocused: Bool
    @ViewBuilder let field: Field

    var body: some View {
        let palette = Theme.current.palette
        let shape = RoundedRectangle(cornerRadius: Layout.points(8))
        VStack(alignment: .leading, spacing: Layout.points(6)) {
            Text(label)
                .font(.app(.labelLarge, .medium))
                .foregroundStyle(Color(isFocused ? palette.text : palette.textMuted))
            field
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focusEffectDisabled()
                .font(.app(.bodyLarge))
                .foregroundStyle(Color(palette.text))
                .padding(.horizontal, Layout.points(16))
                .frame(height: Layout.points(52))
                .background(Color(palette.surface), in: shape)
                .overlay {
                    shape.strokeBorder(
                        isFocused ? Color(palette.focus) : Color(FixedColor.glassBorder),
                        lineWidth: Layout.points(isFocused ? 2 : 1)
                    )
                }
        }
        .padding(.bottom, Layout.points(16))
    }
}

/// Red text; nothing when there is none (Android: ui/components/ErrorText.kt).
struct FormError: View {
    let text: String?
    /// A way on, in a quieter line under it.
    var hint: String?

    var body: some View {
        if let text, !text.isEmpty {
            VStack(spacing: Layout.points(4)) {
                Text(text)
                    .font(.app(.bodyLarge))
                    .foregroundStyle(Color(Theme.current.palette.error))
                if let hint { Text(hint).font(.app(.bodyMedium)).foregroundStyle(Color(Theme.current.palette.textMuted)) }
            }
            .multilineTextAlignment(.center)
            .padding(.bottom, Layout.points(16))
        }
    }
}

/// A button as wide as its title.
struct FittedButton: View {
    let title: String
    let kind: FormButtonStyle.Kind
    let isWorking: Bool
    let act: () -> Void

    var body: some View {
        Button(title, action: act)
            .buttonStyle(FormButtonStyle(kind: kind, isWorking: isWorking))
            .fixedSize()
    }
}

/// A block of the page that can be pressed: a light ground and a ring with focus.
struct QuietButtonStyle: ButtonStyle {
    var scale: CGFloat = 1

    func makeBody(configuration: Configuration) -> some View { Look(scale: scale, label: configuration.label) }

    private struct Look: View {
        let scale: CGFloat
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Layout.points(10))
            label
                .background(isFocused ? Color(FixedColor.glassFillFocused) : .clear, in: shape)
                .overlay {
                    if isFocused { shape.strokeBorder(Color(Theme.current.palette.focus), lineWidth: Layout.points(2)) }
                }
                .scaleEffect(isFocused ? scale : 1)
                .animation(.easeOut(duration: Design.focusTime), value: isFocused)
        }
    }
}

/// The app's button: with focus it takes the theme's main colour, a ring and a little size
/// (Android: ui/components/TvButton.kt).
struct FormButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, subtle }

    let kind: Kind
    /// Drawn as not available, but it keeps the focus: a disabled button would lose it. The model
    /// ignores the press.
    var isWorking = false

    func makeBody(configuration: Configuration) -> some View {
        Look(kind: kind, isWorking: isWorking, label: configuration.label)
    }

    private struct Look: View {
        let kind: Kind
        let isWorking: Bool
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let palette = Theme.current.palette
            let shape = RoundedRectangle(cornerRadius: Layout.points(8))
            let isOff = isWorking || !isEnabled
            label
                .font(.app(.labelLarge, .medium))
                .lineLimit(1)
                .foregroundStyle(Color(isOff ? palette.textMuted : isFocused ? palette.onPrimary : text(palette)))
                .padding(.horizontal, Layout.points(16))
                .padding(.vertical, Layout.points(10))
                .frame(maxWidth: .infinity)
                .background(isOff ? Color(palette.surface) : isFocused ? Color(palette.primary) : fill(palette), in: shape)
                .overlay {
                    if isFocused {
                        shape.strokeBorder(Color(palette.focus), lineWidth: Layout.points(2))
                    }
                }
                .scaleEffect(isFocused ? 1.05 : 1)
                .animation(.easeOut(duration: Design.focusTime), value: isFocused)
        }

        private func text(_ palette: Palette) -> ARGB {
            switch kind {
            case .primary: return ARGB(0xFFFFFFFF)
            case .secondary: return palette.text
            case .subtle: return palette.textMuted
            }
        }

        private func fill(_ palette: Palette) -> Color {
            switch kind {
            case .primary: return Color(palette.primaryIdle)
            case .secondary: return Color(palette.surfaceVariant)
            case .subtle: return .clear
            }
        }
    }
}
