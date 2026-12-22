import PortalCastCore
import SwiftUI

/// Poster, what the movie is, its buttons, cast and more like it (Android:
/// ui/movies/MovieDetailScreen.kt).
struct MoviePage: View {
    private enum Field: Hashable { case about, play, fromStart, list }

    let model: MovieModel
    let server: String?
    let onOpenPerson: (PersonCredit) -> Void
    let onReadAbout: (String) -> Void
    @FocusState private var focus: Field?

    private static let top = "top"

    var body: some View {
        let palette = Theme.current.palette
        let item = model.item
        ZStack(alignment: .topLeading) {
            Backdrop(
                url: ImageAddress.downsized(ImageAddress.resolved(item.heroArtPath, server: server), to: ImageAddress.hero),
                isBlurred: item.backdropPath == nil && item.backdropHdPath == nil
            )
            HStack(alignment: .top, spacing: Layout.points(40)) {
                PosterPicture(url: ImageAddress.resolved(item.screenshotUri, server: server), width: Layout.points(240))
                ScrollViewReader { scroller in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            facts(item, palette).id(Self.top)
                            buttons(palette)
                            if let error = model.error ?? model.extras.error {
                                FormError(text: error).padding(.top, Layout.points(16))
                            }
                            PeopleRow(credits: TitlePageRules.people(of: model.extras.details), server: server, onOpen: onOpenPerson)
                            SimilarRow(extras: model.extras, server: server)
                        }
                        .padding(.bottom, Layout.points(48))
                    }
                    .scrollClipDisabled()
                    // Back up at the buttons, the page shows its title again.
                    .onChange(of: focus) { _, now in
                        if now != nil { withAnimation { scroller.scrollTo(Self.top, anchor: .top) } }
                    }
                }
            }
            .padding(.horizontal, Layout.points(56))
            .padding(.top, Layout.points(48))
        }
        .overlay(alignment: .bottomTrailing) { OpeningNotice(state: model.extras.opening) }
        .ignoresSafeArea()
        .defaultFocus($focus, .play)
        .onChange(of: model.isProgressKnown) { if focus == nil || focus == .about { focus = .play } }
        .onAppear { model.appear() }
    }

    @ViewBuilder
    private func facts(_ item: MediaItem, _ palette: Palette) -> some View {
        let details = model.extras.details
        VStack(alignment: .leading, spacing: 0) {
            TitleHeading(title: item.displayTitle, logo: ImageAddress.resolved(details?.logo ?? item.logoPath, server: server))
            FactLine(text: Formatting.metaLine(item), size: .titleSmall).padding(.top, Layout.points(10))
            DetailFacts(item: item, details: details)
            if let writers = details?.writers ?? item.writers, !writers.isEmpty {
                FactLine(text: "Written by: \(writers)", size: .bodyMedium).padding(.top, Layout.points(6))
            }
            AboutBlock(
                overview: TitlePageRules.overview(of: item), credits: TitlePageRules.credits(item: item, details: details),
                hint: Copy.Title.moreAboutFilm, size: .bodyLarge
            ) { onReadAbout(TitlePageRules.about(item: item, details: details)) }
                .focused($focus, equals: .about)
                .frame(maxWidth: Layout.points(780), alignment: .leading)
                .padding(.top, Layout.points(12))
        }
    }

    @ViewBuilder
    private func buttons(_ palette: Palette) -> some View {
        HStack(spacing: Layout.points(16)) {
            if !model.isProgressKnown {
                Text(Copy.loading).font(.app(.bodyLarge)).foregroundStyle(Color(palette.textMuted))
            } else {
                if let resume = model.resumeMs {
                    button(Formatting.resumeFrom(ms: resume), .primary, .play) { model.play(fromStart: false) }
                    button(Copy.Player.playFromStart, .secondary, .fromStart) { model.play(fromStart: true) }
                } else {
                    button(model.isStarting ? Copy.Player.starting : Copy.play, .primary, .play) { model.play(fromStart: true) }
                }
                if let isInList = model.extras.isInList {
                    FittedButton(title: isInList ? Copy.Title.inList : Copy.Title.addToList, kind: .secondary, isWorking: false) {
                        model.extras.toggleList()
                    }
                    .focused($focus, equals: .list)
                }
            }
        }
        .focusSection()
        .padding(.top, Layout.points(28))
    }

    private func button(_ title: String, _ kind: FormButtonStyle.Kind, _ field: Field, act: @escaping () -> Void) -> some View {
        FittedButton(title: title, kind: kind, isWorking: model.isStarting, act: act).focused($focus, equals: field)
    }
}
