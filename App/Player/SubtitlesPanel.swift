import PortalCastCore
import SwiftUI

/// Subtitles, or audio tracks, over the player (Android: ui/player/SubtitlePanel.kt).
struct SubtitlesPanel: View {
    let model: SubtitlesModel
    @FocusState private var focus: String?

    static func controller(_ model: SubtitlesModel) -> UIViewController {
        let controller = UIHostingController(rootView: SubtitlesPanel(model: model))
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        return controller
    }

    private static let off = "off"

    var body: some View {
        // Closing, it shows what it had until it is gone.
        let panel = model.state.panel ?? .init()
        SidePanel(
            title: panel.isAudio ? Copy.Player.audio : Copy.Player.subtitles, subtitle: panel.isAudio ? nil : "Now: \(panel.activeLabel)",
            width: 540, onClose: { model.close() }
        ) {
            if !panel.isAudio, let message = panel.message {
                Text(message)
                    .font(.app(.bodyMedium)).foregroundStyle(Color(FixedColor.rating)).lineLimit(3)
                    .padding(.leading, Layout.points(12)).padding(.bottom, Layout.points(8))
            }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Layout.points(2)) {
                    if panel.isAudio { audio(panel) } else { subtitles(panel) }
                }
                .padding(.horizontal, Layout.points(6))
                .padding(.vertical, Layout.points(4))
            }
        }
        .defaultFocus($focus, first(of: panel))
    }

    private func first(of panel: SubtitlesModel.Panel) -> String {
        guard panel.isAudio else { return Self.off }
        return (panel.audio.first(where: \.isSelected) ?? panel.audio.first)?.id ?? Self.off
    }

    @ViewBuilder
    private func audio(_ panel: SubtitlesModel.Panel) -> some View {
        if panel.audio.isEmpty {
            Text("No audio tracks reported yet.")
                .font(.app(.bodyMedium)).foregroundStyle(Color(Theme.current.palette.textMuted)).padding(Layout.points(12))
        }
        ForEach(panel.audio) { track in
            PanelRow(label: track.label, isSelected: track.isSelected) { model.selectAudio(track.id) }.focused($focus, equals: track.id)
        }
    }

    @ViewBuilder
    private func subtitles(_ panel: SubtitlesModel.Panel) -> some View {
        PanelRow(label: SubtitlesModel.off, isSelected: panel.activeLabel == SubtitlesModel.off) { model.turnOff() }
            .focused($focus, equals: Self.off)
        ForEach(panel.files, id: \.url) { file in
            PanelRow(label: file.label, detail: "File beside the video", isSelected: panel.activeFile == file.url) { model.pick(file) }
        }
        ForEach(panel.embedded) { track in
            PanelRow(label: track.label, detail: "Built in", isSelected: track.isSelected) { model.select(embedded: track.id) }
        }

        PanelSection(title: "Find online")
        TextField("", text: Binding { model.state.panel?.query ?? "" } set: { model.set(query: $0) })
            .font(.app(.bodyLarge))
            .submitLabel(.search)
            .onSubmit { model.searchOnline() }
            .accessibilityLabel("Search")
        // They stay on while busy, so that the focus does; the model ignores the press.
        HStack(spacing: Layout.points(8)) {
            FittedButton(title: panel.isFinding ? "Finding…" : "Best match", kind: .primary, isWorking: false) { model.findBest() }
            FittedButton(title: panel.isSearching ? "Searching…" : "Search online", kind: .secondary, isWorking: false) { model.searchOnline() }
        }
        .padding(.top, Layout.points(8))
        .padding(.bottom, Layout.points(4))
        .focusSection()
        PanelRow(label: "Language", value: SubtitleRules.languageName(panel.language), leadsOn: true) { model.nextLanguage() }
        ForEach(panel.results ?? []) { result in
            PanelRow(
                label: result.releaseName ?? "Subtitle",
                detail: SubtitleRules.detail(of: result, isLoading: panel.loading == result.id, hasFailed: panel.failed.contains(result.id)),
                isSelected: panel.active == result.id
            ) { model.pick(result) }
        }

        PanelSection(title: "Timing")
        timing
    }

    private var timing: some View {
        let palette = Theme.current.palette
        return VStack(alignment: .leading, spacing: Layout.points(8)) {
            Text(SubtitleRules.delayLabel(model.state.delayMs)).font(.app(.titleSmall, .medium)).foregroundStyle(Color(palette.text))
            if model.state.isExternal {
                HStack(spacing: Layout.points(8)) {
                    FittedButton(title: "− 0.25 s", kind: .secondary, isWorking: false) { model.shift(byMs: -SubtitleRules.delayStepMs) }
                    FittedButton(title: "+ 0.25 s", kind: .secondary, isWorking: false) { model.shift(byMs: SubtitleRules.delayStepMs) }
                    FittedButton(title: "Reset", kind: .secondary, isWorking: false) { model.resetDelay() }
                }
                .focusSection()
            }
            Text(model.state.isExternal ? "− shows them earlier, + later. Saved for this title." : "Timing works with online subtitles.")
                .font(.app(.bodySmall)).foregroundStyle(Color(palette.textMuted))
        }
        .padding(.leading, Layout.points(12))
        .padding(.bottom, Layout.points(8))
    }
}
