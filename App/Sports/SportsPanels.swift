import PortalCastCore
import SwiftUI

/// The game is on several channels: which one.
struct GameChannels: View {
    let title: String
    let channels: [Channel]
    let onPick: (Channel) -> Void
    let onDismiss: () -> Void
    @FocusState private var focus: Int?

    var body: some View {
        let palette = Theme.current.palette
        ZStack {
            Color(palette.glassScrim)
            VStack(alignment: .leading, spacing: Layout.points(10)) {
                Text(title).font(.app(.titleLarge)).foregroundStyle(Color(palette.text))
                Text("The guide shows it on").font(.app(.bodyMedium)).foregroundStyle(Color(palette.textMuted))
                ForEach(Array(channels.enumerated()), id: \.offset) { i, channel in
                    Button(channel.displayName) { onPick(channel) }
                        .buttonStyle(FormButtonStyle(kind: .secondary))
                        .focused($focus, equals: i)
                }
            }
            .padding(Layout.points(24))
            .frame(width: Layout.points(520))
            .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: Layout.points(16)))
        }
        .ignoresSafeArea()
        .defaultFocus($focus, 0)
        .onExitCommand(perform: onDismiss)
    }
}

/// Every league by sport; the viewer's are ticked. Back leaves without saving.
struct LeaguesView: View {
    private enum Field: Hashable { case save, league(String) }

    let model: LeaguesModel
    let onClose: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        let palette = Theme.current.palette
        let columns = Array(repeating: GridItem(.flexible(), spacing: Layout.points(10)), count: 4)
        ZStack {
            Color(palette.background)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Layout.points(16)) {
                    Text("Choose sports").font(.app(.headlineSmall)).foregroundStyle(Color(palette.text))
                    Text("\(model.chosen.count) / \(model.max)").font(.app(.bodyMedium)).foregroundStyle(Color(palette.textMuted))
                    Spacer()
                    FittedButton(title: model.isSaving ? "Saving…" : "Save", kind: .primary, isWorking: model.isSaving || model.chosen.isEmpty) {
                        model.save()
                    }
                    .focused($focus, equals: .save)
                    FittedButton(title: Copy.cancel, kind: .secondary, isWorking: false, act: onClose)
                }
                .focusSection()
                if let error = model.error { FormError(text: error).padding(.top, Layout.points(8)) }
                if model.isLoading {
                    Text(Copy.loading).font(.app(.bodyLarge)).foregroundStyle(Color(palette.textMuted)).padding(.top, Layout.points(24))
                }
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Layout.points(8)) {
                        ForEach(model.bySport) { group in
                            Section {
                                ForEach(group.leagues) { league in
                                    let isOn = model.chosen.contains(league.id)
                                    Button((isOn ? "✓  " : "") + league.name) { model.toggle(league.id) }
                                        .buttonStyle(FormButtonStyle(kind: isOn ? .primary : .subtle))
                                        .focused($focus, equals: .league(league.id))
                                        .accessibilityLabel(league.name)
                                        .accessibilityAddTraits(isOn ? .isSelected : [])
                                }
                            } header: {
                                Text(group.sport).font(.app(.titleMedium, .semibold)).foregroundStyle(Color(palette.text)).padding(.top, Layout.points(10))
                            }
                        }
                    }
                    .padding(.horizontal, Layout.points(8))
                    .padding(.top, Layout.points(12))
                    .padding(.bottom, Layout.points(24))
                }
                .focusSection()
            }
            .padding(.horizontal, Layout.points(48))
            .padding(.top, Layout.points(24))
        }
        .ignoresSafeArea()
        .onChange(of: model.isLoading) { if let first = model.leagues.first { focus = .league(first.id) } }
        .onExitCommand(perform: onClose)
    }
}
