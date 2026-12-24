import PortalCastCore
import SwiftUI

/// A title in several languages or qualities: which one (Android: ui/discover/DiscoverCards.kt
/// VariantPickerDialog).
struct VersionPicker: View {
    let versions: [MediaItem]
    let server: String?
    let onPick: (MediaItem) -> Void
    let onDismiss: () -> Void
    @FocusState private var focus: Int?

    static func controller(
        versions: [MediaItem], server: String?, onPick: @escaping (MediaItem) -> Void, onDismiss: @escaping () -> Void
    ) -> UIViewController {
        let view = VersionPicker(versions: versions, server: server, onPick: onPick, onDismiss: onDismiss)
        let controller = UIHostingController(rootView: view)
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        return controller
    }

    private var title: String { versions.lazy.map(\.displayTitle).first { !$0.isEmpty } ?? "Choose a version" }

    private var facts: String {
        guard let first = versions.first else { return "" }
        return [first.displayYear, first.displayRating, first.displayGenres].compactMap { $0 }.joined(separator: "  ·  ")
    }

    private var poster: String? {
        let path = versions.lazy.compactMap(\.screenshotUri).first { !$0.isEmpty }
        return ImageAddress.downsized(ImageAddress.resolved(path, server: server), to: ImageAddress.cardPoster)
    }

    var body: some View {
        let palette = Theme.current.palette
        let shape = RoundedRectangle(cornerRadius: Layout.points(16))
        ZStack {
            Color(palette.glassScrim).ignoresSafeArea()
            HStack(alignment: .top, spacing: Layout.points(28)) {
                PosterPicture(url: poster, width: Layout.points(170))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.app(.headlineSmall, .bold))
                        .foregroundStyle(Color(palette.text))
                        .lineLimit(2)
                    if !facts.isEmpty {
                        Text(facts)
                            .font(.app(.bodyMedium))
                            .foregroundStyle(Color(palette.textMuted))
                            .padding(.top, Layout.points(4))
                    }
                    Text(Copy.Home.availableVersions(versions.count))
                        .font(.app(.bodyMedium))
                        .foregroundStyle(Color(palette.textMuted))
                        .padding(.top, Layout.points(10))
                        .padding(.bottom, Layout.points(12))
                    ScrollView {
                        VStack(spacing: Layout.points(10)) {
                            ForEach(Array(versions.enumerated()), id: \.offset) { index, version in
                                Button { onPick(version) } label: { VersionRow(index: index, version: version) }
                                    .buttonStyle(VersionButtonStyle())
                                    .focused($focus, equals: index)
                            }
                        }
                        .padding(.vertical, Layout.points(6))
                        .padding(.horizontal, Layout.points(8))
                    }
                    .frame(maxHeight: Layout.points(330))
                    HStack {
                        Spacer()
                        Button(Copy.cancel, action: onDismiss)
                            .buttonStyle(FormButtonStyle(kind: .subtle))
                            .frame(width: Layout.points(110))
                    }
                    .padding(.top, Layout.points(12))
                }
            }
            .padding(Layout.points(28))
            .frame(width: Layout.points(820))
            .background(Color(palette.background).opacity(0.92), in: shape)
            .overlay { shape.strokeBorder(Color(FixedColor.glassBorder), lineWidth: Layout.points(1)) }
        }
        .defaultFocus($focus, 0)
        .onExitCommand(perform: onDismiss)
    }
}

private struct VersionRow: View {
    let index: Int
    let version: MediaItem

    var body: some View {
        let palette = Theme.current.palette
        let named = version.variantLabel.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let label = VersionLabel(named ?? version.displayTitle)
        HStack(spacing: Layout.points(16)) {
            Text("\(index + 1)")
                .font(.app(.labelLarge, .medium))
                .frame(width: Layout.points(32), height: Layout.points(32))
                .background(Color(FixedColor.glassFillFocused), in: Circle())
            Text(label.primary)
                .font(.app(.titleMedium, .semibold))
                .lineLimit(1)
            Spacer(minLength: Layout.points(12))
            HStack(spacing: Layout.points(6)) {
                ForEach(Array(label.chips.enumerated()), id: \.offset) { _, chip in
                    let color = Color(chip.kind == .quality ? palette.primary : palette.secondary)
                    Text(chip.text)
                        .font(.app(.labelMedium, .medium))
                        .foregroundStyle(color)
                        .padding(.horizontal, Layout.points(8))
                        .padding(.vertical, Layout.points(3))
                        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: Layout.points(6)))
                }
            }
        }
        .foregroundStyle(Color(palette.text))
        .padding(.horizontal, Layout.points(18))
        .padding(.vertical, Layout.points(14))
    }
}

private struct VersionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Look(label: configuration.label) }

    private struct Look: View {
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Layout.points(Design.cardRadius))
            label
                .background(Color(isFocused ? FixedColor.glassFillFocused : FixedColor.glassFill), in: shape)
                .overlay {
                    shape.strokeBorder(
                        isFocused ? Color(Theme.current.palette.focus) : Color(FixedColor.glassBorder),
                        lineWidth: Layout.points(isFocused ? Design.cardRing : 1)
                    )
                }
                .scaleEffect(isFocused ? 1.03 : 1)
                .animation(.easeOut(duration: Design.focusTime), value: isFocused)
        }
    }
}

/// A poster in SwiftUI, from the same store as everywhere.
struct PosterPicture: View {
    let url: String?
    let width: CGFloat
    /// The corners in dp.
    var radius = Design.cardRadius
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        ZStack {
            Color(FixedColor.glassFill)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Layout.points(radius)))
        .task(id: url) {
            guard let url else { return }
            image = await ImageStore.shared.image(url, pixels: CGSize(width: width * scale, height: width * 1.5 * scale))
        }
    }
}
