import PortalCastCore
import SwiftUI

/// Settings (Android: ui/settings/SettingsScreen.kt). Another theme is seen here at once: this page
/// follows it by itself.
struct SettingsView: View {
    private enum Field: Hashable { case theme(ThemeId), direct, userName, password, apiKey, subdl }

    @Bindable var model: SettingsModel
    let server: String?
    let onClose: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        let palette = Theme.current.palette
        ZStack {
            Color(palette.background)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings").font(.app(.headlineLarge)).foregroundStyle(Color(palette.text)).padding(.bottom, Layout.points(24))
                    section("Server") { InfoRow(title: server ?? "Not set") }
                    section("Signed in as") { InfoRow(title: model.user?.displayName ?? "Not signed in", detail: userLine) }
                    section("Theme") {
                        ForEach(ThemeId.allCases, id: \.self) { theme in
                            ThemeRow(theme: theme, isPicked: theme == Theme.current.id) { model.choose(theme) }
                                .focused($focus, equals: .theme(theme))
                        }
                    }
                    section("Playback") {
                        SettingRow(title: "Direct live streams", detail: directLine) { model.toggleDirectLive() } leading: {
                            EmptyView()
                        } trailing: {
                            Text(model.isDirectLive ? "On" : "Off")
                        }
                        .focused($focus, equals: .direct)
                        .accessibilityValue(model.isDirectLive ? "On" : "Off")
                    }
                    subtitleAccounts
                    Button("Sign out") { model.signOut() }.buttonStyle(FormButtonStyle(kind: .primary)).padding(.bottom, Layout.points(12))
                    Button(Copy.back, action: onClose).buttonStyle(FormButtonStyle(kind: .subtle)).padding(.bottom, Layout.points(24))
                    Text("PortalCast \(AppEnvironment.version)").font(.app(.bodySmall)).foregroundStyle(Color(palette.textMuted))
                }
                .frame(width: Layout.points(656), alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Layout.points(40))
            }
        }
        .ignoresSafeArea()
        .defaultFocus($focus, .theme(ThemeId.allCases[0]))
    }

    private var userLine: String? {
        guard let user = model.user else { return nil }
        return [user.email, user.role ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var directLine: String {
        model.isDirectLive
            ? "Live TV plays straight from the provider's CDN, if the server allows it (ALLOW_DIRECT_STREAMS); otherwise it is relayed."
            : "Live TV is relayed through the PortalCast server (default; works everywhere, provider address stays hidden)."
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Layout.points(4)) {
            Text(title).font(.app(.labelLarge, .medium)).foregroundStyle(Color(Theme.current.palette.textMuted)).padding(.bottom, Layout.points(4))
            content()
        }
        .padding(.bottom, Layout.points(20))
    }

    // MARK: Subtitle accounts

    @ViewBuilder
    private var subtitleAccounts: some View {
        section("Subtitle accounts") {
            if model.hasNoAccounts {
                InfoRow(title: "Not available", detail: "Update the PortalCast server to add your own subtitle accounts.")
            } else {
                openSubtitles
                subdl
                if let message = model.message {
                    Text(message).font(.app(.bodyMedium)).foregroundStyle(Color(Theme.current.palette.textMuted)).padding(.top, Layout.points(4))
                }
            }
        }
    }

    @ViewBuilder
    private var openSubtitles: some View {
        let own = model.accounts
        InfoRow(title: SubtitleAccounts.openSubtitlesLine(own), detail: own.map(\.openSubtitlesKeyLine)).padding(.bottom, Layout.points(8))
        FormField(label: "OpenSubtitles username", isFocused: focus == .userName) {
            TextField("", text: $model.userName).textContentType(.username).focused($focus, equals: .userName)
        }
        FormField(label: "Password", isFocused: focus == .password) {
            SecureField("", text: $model.password).textContentType(.password).focused($focus, equals: .password)
        }
        FormField(label: "API key (optional)", isFocused: focus == .apiKey) {
            SecureField("Only if the server has none", text: $model.apiKey).focused($focus, equals: .apiKey)
        }
        buttons("Save OpenSubtitles", save: model.saveOpenSubtitles, canRemove: own?.isLinked == true || own?.hasOwnKey == true, remove: model.removeOpenSubtitles)
    }

    @ViewBuilder
    private var subdl: some View {
        InfoRow(title: SubtitleAccounts.subdlLine(model.accounts), detail: "Second subtitle source. Free key at subdl.com.")
            .padding(.vertical, Layout.points(8))
        FormField(label: "SubDL API key", isFocused: focus == .subdl) {
            SecureField("", text: $model.subdlKey).focused($focus, equals: .subdl)
        }
        buttons("Save SubDL key", save: model.saveSubdl, canRemove: model.accounts?.hasOwnSubdlKey == true, remove: model.removeSubdl)
    }

    private func buttons(_ title: String, save: @escaping () -> Void, canRemove: Bool, remove: @escaping () -> Void) -> some View {
        HStack(spacing: Layout.points(10)) {
            FittedButton(title: model.isBusy ? "Saving…" : title, kind: .primary, isWorking: model.isBusy, act: save)
            if canRemove { FittedButton(title: "Remove", kind: .secondary, isWorking: model.isBusy, act: remove) }
        }
        .focusSection()
    }
}

/// Something to read, in the look of the rows that can be pressed.
private struct InfoRow: View {
    let title: String
    var detail: String?

    var body: some View {
        let palette = Theme.current.palette
        VStack(alignment: .leading, spacing: Layout.points(2)) {
            Text(title).font(.app(.titleMedium, .medium)).foregroundStyle(Color(palette.text))
            if let detail, !detail.isEmpty { Text(detail).font(.app(.bodyMedium)).foregroundStyle(Color(palette.textMuted)) }
        }
        .padding(.horizontal, Layout.points(16))
        .padding(.vertical, Layout.points(14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: Layout.points(10)))
    }
}

/// A theme to pick: its name, what it looks like, and its page, panel and main colours.
private struct ThemeRow: View {
    let theme: ThemeId
    let isPicked: Bool
    let onPick: () -> Void

    var body: some View {
        let own = Palette.of(theme)
        SettingRow(title: theme.label, detail: theme.description, onPress: onPick) {
            HStack(spacing: Layout.points(4)) {
                ForEach(Array([own.background, own.surfaceVariant, own.primary].enumerated()), id: \.offset) { _, color in
                    Circle().fill(Color(color)).frame(width: Layout.points(18), height: Layout.points(18))
                        .overlay { Circle().strokeBorder(Color(FixedColor.glassBorder), lineWidth: Layout.points(1)) }
                }
            }
        } trailing: {
            Image(systemName: "checkmark").foregroundStyle(Color(Theme.current.palette.focus)).opacity(isPicked ? 1 : 0)
        }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private struct SettingRow<Leading: View, Trailing: View>: View {
    let title: String
    let detail: String
    let onPress: () -> Void
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        Button(action: onPress) {
            HStack(spacing: Layout.points(16)) {
                leading
                VStack(alignment: .leading, spacing: Layout.points(2)) {
                    Text(title).font(.app(.titleMedium, .medium))
                    Text(detail).font(.app(.bodyMedium)).foregroundStyle(Color(Theme.current.palette.textMuted)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                trailing.font(.app(.titleMedium, .medium))
            }
            .padding(.horizontal, Layout.points(16))
            .padding(.vertical, Layout.points(12))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }

    private struct RowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Look(label: configuration.label) }

        private struct Look: View {
            let label: ButtonStyleConfiguration.Label
            @Environment(\.isFocused) private var isFocused

            var body: some View {
                let palette = Theme.current.palette
                let shape = RoundedRectangle(cornerRadius: Layout.points(10))
                label
                    .foregroundStyle(Color(palette.text))
                    .background(Color(isFocused ? palette.surfaceVariant : palette.surface), in: shape)
                    .overlay { if isFocused { shape.strokeBorder(Color(palette.focus), lineWidth: Layout.points(2)) } }
                    .animation(.easeOut(duration: Design.focusTime), value: isFocused)
            }
        }
    }
}

/// Settings in the navigation. The pages under it are drawn once, in the theme they began with: after
/// another one was picked they are made anew when this one closes.
final class SettingsViewController: UIHostingController<SettingsView> {
    private final class Closer { var close: (() -> Void)? }

    private let began = Theme.current.id
    private let onNewTheme: () -> Void

    init(app: AppEnvironment, server: String?, onNewTheme: @escaping () -> Void) {
        self.onNewTheme = onNewTheme
        let closer = Closer()
        super.init(rootView: SettingsView(model: SettingsModel(app: app), server: server) { closer.close?() })
        closer.close = { [weak self] in self?.close() }
    }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let menu = UITapGestureRecognizer(target: self, action: #selector(close))
        menu.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menu)
    }

    @objc private func close() {
        if Theme.current.id == began { navigationController?.popViewController(animated: true) } else { onNewTheme() }
    }
}
