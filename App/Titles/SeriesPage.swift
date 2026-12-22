import Observation
import PortalCastCore
import SwiftUI

/// The show itself, left of its episodes: title, facts, Resume, My List (Android:
/// ui/series/SeriesDetailScreen.kt). The episodes lie over its right side (EpisodesView).
struct SeriesPage: View {
    enum Field: Hashable { case resume, more }

    /// How the controller sends the focus to one of the buttons.
    @MainActor
    @Observable
    final class FocusWish {
        var field: Field?
    }

    static let columnWidth = 380.0

    let model: SeriesModel
    let server: String?
    let wish: FocusWish
    let onReadAbout: () -> Void
    let onOpenPeople: () -> Void
    let onShowMore: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        let series = model.state.series
        let hasBackdrop = series.backdropPath != nil || series.backdropHdPath != nil
        ZStack(alignment: .topLeading) {
            Backdrop(
                url: ImageAddress.downsized(ImageAddress.resolved(series.heroArtPath, server: server), to: ImageAddress.hero),
                isBlurred: !hasBackdrop
            )
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: Layout.points(22)) {
                        if !hasBackdrop, let poster = ImageAddress.resolved(series.screenshotUri, server: server) {
                            PosterPicture(url: poster, width: Layout.points(140))
                        }
                        about(series)
                    }
                    buttons
                }
                .padding(.bottom, Layout.points(24))
            }
            .scrollClipDisabled()
            .focusSection()
            .frame(width: Layout.points(Self.columnWidth))
            .padding(.leading, Layout.points(56))
            .padding(.top, Layout.points(40))
        }
        .overlay(alignment: .bottomTrailing) { OpeningNotice(state: model.extras.opening) }
        .ignoresSafeArea()
        .onChange(of: wish.field) { _, field in
            guard let field else { return }
            focus = field
            wish.field = nil
        }
    }

    private func about(_ series: MediaItem) -> some View {
        let details = model.extras.details
        return VStack(alignment: .leading, spacing: 0) {
            TitleHeading(
                title: series.displayTitle.isEmpty ? "Series" : series.displayTitle,
                logo: ImageAddress.resolved(details?.logo ?? series.logoPath, server: server), isLarge: false
            )
            Text(TitlePageRules.seriesMeta(series, seasons: model.state.seasons.count, episodes: model.state.episodes.total))
                .font(.app(.titleSmall))
                .foregroundStyle(Color(Theme.current.palette.textMuted))
                .padding(.top, Layout.points(6))
            DetailFacts(item: series, details: details)
            AboutBlock(
                overview: TitlePageRules.overview(of: series), credits: TitlePageRules.seriesCredits(item: series, details: details),
                hint: Copy.Title.moreAboutShow, size: .bodyMedium, creditLines: 2, onOpen: onReadAbout
            )
            .padding(.top, Layout.points(6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var buttons: some View {
        if let title = model.state.resumeTitle {
            FittedButton(title: title, kind: .primary, isWorking: model.state.isStarting) { model.resume() }
                .focused($focus, equals: .resume)
                .padding(.top, Layout.points(14))
        }
        if let notice = model.state.nextNotice {
            Text(notice).font(.app(.bodyMedium)).foregroundStyle(Color(Theme.current.palette.textMuted)).padding(.top, Layout.points(14))
        }
        if let error = model.state.playError ?? model.extras.error {
            FormError(text: error).padding(.top, Layout.points(8))
        }
        // Three of them can be wider than the column: under each other then.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Layout.points(12)) { extraButtons }
            VStack(alignment: .leading, spacing: Layout.points(10)) { extraButtons }
        }
        .padding(.vertical, Layout.points(10))
    }

    @ViewBuilder
    private var extraButtons: some View {
        if TitlePageRules.people(of: model.extras.details).contains(where: { $0.person.id != nil }) {
            FittedButton(title: Copy.Title.castAndCrew, kind: .secondary, isWorking: false, act: onOpenPeople)
        }
        if let isInList = model.extras.isInList {
            FittedButton(title: isInList ? Copy.Title.inList : Copy.Title.addToList, kind: .secondary, isWorking: false) {
                model.extras.toggleList()
            }
        }
        if !model.extras.similar.isEmpty {
            FittedButton(title: Copy.Title.moreLikeThis, kind: .secondary, isWorking: false, act: onShowMore)
                .focused($focus, equals: .more)
        }
    }
}

/// Everybody of a title, over its page (Android: ui/components/PeopleRow.kt CastAndCrewDialog).
struct PeoplePage: View {
    let title: String
    let credits: [TitlePageRules.Credit]
    let server: String?
    let onOpen: (PersonCredit) -> Void

    var body: some View {
        let palette = Theme.current.palette
        let gap = Layout.points(8)
        ZStack {
            Color(palette.glassScrim)
            VStack(alignment: .leading, spacing: Layout.points(16)) {
                Text("\(title) · \(Copy.Title.castAndCrew)")
                    .font(.app(.headlineSmall)).foregroundStyle(Color(palette.text)).lineLimit(1)
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Layout.points(116)), spacing: gap)], spacing: gap) {
                        ForEach(credits, id: \.self) { PersonButton(credit: $0, server: server, onOpen: onOpen) }
                    }
                    .padding(Layout.points(6))
                }
            }
            .padding(Layout.points(28))
            .frame(width: Layout.points(900), height: Layout.points(460))
            .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: Layout.points(16)))
        }
        .ignoresSafeArea()
    }
}
