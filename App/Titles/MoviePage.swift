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
            Backdrop(url: ImageAddress.downsized(ImageAddress.resolved(item.heroArtPath, server: server), to: ImageAddress.hero))
            HStack(alignment: .top, spacing: Layout.points(40)) {
                PosterPicture(url: ImageAddress.resolved(item.screenshotUri, server: server), width: Layout.points(240))
                ScrollViewReader { scroller in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            facts(item, palette).id(Self.top)
                            buttons(palette)
                            if let error = model.error {
                                FormError(text: error).padding(.top, Layout.points(16))
                            }
                            people(palette)
                            moreLikeThis(palette)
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
        .overlay(alignment: .bottomTrailing) { notice(palette) }
        .ignoresSafeArea()
        .defaultFocus($focus, .play)
        .onChange(of: model.isProgressKnown) { if focus == nil || focus == .about { focus = .play } }
        .onAppear { model.appear() }
    }

    /// A title of "More Like This" is being looked up, or cannot be opened.
    @ViewBuilder
    private func notice(_ palette: Palette) -> some View {
        let text = model.opening.isOpening ? Copy.Home.opening : model.opening.error
        if let text {
            Text(text)
                .font(.app(.bodyLarge))
                .foregroundStyle(Color(model.opening.error == nil ? palette.text : palette.error))
                .padding(.horizontal, Layout.points(16))
                .padding(.vertical, Layout.points(8))
                .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: Layout.points(8)))
                .padding(Layout.points(24))
        }
    }

    @ViewBuilder
    private func facts(_ item: MediaItem, _ palette: Palette) -> some View {
        let details = model.details
        VStack(alignment: .leading, spacing: 0) {
            TitleHeading(title: item.displayTitle, logo: ImageAddress.resolved(details?.logo ?? item.logoPath, server: server))
            line(Formatting.metaLine(item), .titleSmall, palette.textMuted).padding(.top, Layout.points(10))
            if let tagline = details?.tagline ?? item.tagline, !tagline.isEmpty {
                line(tagline, .titleMedium, palette.textMuted).italic().padding(.top, Layout.points(10))
            }
            line(TitlePageRules.facts(item: item, details: details), .bodyMedium, palette.textMuted).padding(.top, Layout.points(8))
            if let writers = details?.writers ?? item.writers, !writers.isEmpty {
                line("Written by: \(writers)", .bodyMedium, palette.textMuted).padding(.top, Layout.points(6))
            }
            about(item, palette)
        }
    }

    @ViewBuilder
    private func line(_ text: String, _ size: TextSize, _ color: ARGB) -> some View {
        if !text.isEmpty {
            Text(text).font(.app(size)).foregroundStyle(Color(color)).lineLimit(1)
        }
    }

    /// Cut short here; OK opens all of it.
    @ViewBuilder
    private func about(_ item: MediaItem, _ palette: Palette) -> some View {
        let overview = TitlePageRules.overview(of: item)
        let credits = TitlePageRules.credits(item: item, details: model.details)
        if overview != nil || !credits.isEmpty {
            Button { onReadAbout(TitlePageRules.about(item: item, details: model.details)) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if let overview {
                        Text(overview).font(.app(.bodyLarge)).foregroundStyle(Color(palette.text)).lineLimit(3)
                            .padding(.bottom, Layout.points(8))
                    }
                    ForEach(credits, id: \.self) { credit in
                        Text(credit).font(.app(.bodySmall)).foregroundStyle(Color(palette.textMuted)).lineLimit(1)
                    }
                    Text(Copy.Title.moreAboutFilm).font(.app(.labelSmall)).foregroundStyle(Color(palette.textMuted))
                        .padding(.top, Layout.points(6))
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Layout.points(6))
                .padding(.vertical, Layout.points(4))
            }
            .buttonStyle(QuietButtonStyle())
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
                if let isInList = model.isInList {
                    FittedButton(title: isInList ? Copy.Title.inList : Copy.Title.addToList, kind: .secondary, isWorking: false) {
                        model.toggleList()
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

    @ViewBuilder
    private func people(_ palette: Palette) -> some View {
        let credits = TitlePageRules.people(of: model.details)
        if !credits.isEmpty {
            section(Copy.Title.castAndCrew, palette) {
                ForEach(credits, id: \.self) { credit in
                    let tile = PersonTile(credit: credit, server: server)
                    if credit.person.id == nil {
                        tile
                    } else {
                        Button { onOpenPerson(credit.person) } label: { tile }.buttonStyle(QuietButtonStyle(scale: 1.06))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func moreLikeThis(_ palette: Palette) -> some View {
        if !model.similar.isEmpty {
            section(Copy.Title.moreLikeThis, palette) {
                ForEach(model.similar) { item in
                    Button { model.opener.open(item) } label: { PosterTile(item: item, server: server) }
                        .buttonStyle(QuietButtonStyle(scale: 1.06))
                }
            }
        }
    }

    private func section(_ title: String, _ palette: Palette, @ViewBuilder content: () -> some View) -> some View {
        let tiles = content()
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.app(.labelLarge, .medium)).foregroundStyle(Color(palette.textMuted))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Layout.points(10)) { tiles }
                    .padding(.vertical, Layout.points(12))
                    .padding(.horizontal, Layout.points(6))
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .padding(.top, Layout.points(18))
    }
}

/// The title's own lettering when there is one, else its name.
private struct TitleHeading: View {
    let title: String
    let logo: String?
    @State private var picture: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        let size = CGSize(width: Layout.points(520), height: Layout.points(120))
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
                    .frame(maxWidth: size.width, maxHeight: size.height, alignment: .leading)
                    .accessibilityLabel(title)
            } else {
                Text(title.isEmpty ? Copy.untitled : title)
                    .font(.app(.displaySmall))
                    .foregroundStyle(Color(Theme.current.palette.text))
                    .lineLimit(2)
            }
        }
        .task(id: logo) {
            guard let logo else { return }
            picture = await ImageStore.shared.image(logo, pixels: CGSize(width: size.width * scale, height: size.height * scale))
        }
    }
}

/// The title's picture over the whole page, dimmed and faded into it.
private struct Backdrop: View {
    let url: String?
    @State private var picture: UIImage?

    var body: some View {
        let ground = Color(Theme.current.palette.background)
        ZStack {
            ground
            if let picture { Image(uiImage: picture).resizable().scaledToFill().opacity(0.45) }
            LinearGradient(
                stops: [.init(color: ground, location: 0), .init(color: ground.opacity(0.75), location: 0.55), .init(color: ground.opacity(0.2), location: 1)],
                startPoint: .leading, endPoint: .trailing
            )
            LinearGradient(stops: [.init(color: ground.opacity(0), location: 0.5), .init(color: ground, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: 1920, height: 1080)
        .clipped()
        .task(id: url) {
            guard let url else { return }
            picture = await ImageStore.shared.image(url, pixels: CGSize(width: 1280, height: 720))
        }
        .accessibilityHidden(true)
    }
}

private struct PersonTile: View {
    let credit: TitlePageRules.Credit
    let server: String?

    var body: some View {
        let palette = Theme.current.palette
        VStack(spacing: 0) {
            RoundPhoto(name: credit.person.name, url: ImageAddress.resolved(credit.person.photo, server: server), side: Layout.points(72))
            Text(credit.person.name).font(.app(.labelMedium, .medium)).foregroundStyle(Color(palette.text))
                .lineLimit(2).padding(.top, Layout.points(6))
            if let line = credit.line {
                Text(line).font(.app(.labelSmall)).foregroundStyle(Color(palette.textMuted)).lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, Layout.points(8))
        .padding(.horizontal, Layout.points(4))
        .frame(width: Layout.points(104))
    }
}

private struct RoundPhoto: View {
    let name: String
    let url: String?
    let side: CGFloat
    @State private var picture: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        ZStack {
            Color(Theme.current.palette.surface)
            if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                Text(name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined())
                    .font(.app(.titleMedium)).foregroundStyle(Color(Theme.current.palette.textMuted))
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .task(id: url) {
            guard let url else { return }
            picture = await ImageStore.shared.image(url, pixels: CGSize(width: side * scale, height: side * scale))
        }
    }
}

private struct PosterTile: View {
    let item: MediaItem
    let server: String?

    var body: some View {
        let width = Layout.points(118)
        VStack(alignment: .leading, spacing: Layout.points(8)) {
            PosterPicture(
                url: ImageAddress.downsized(ImageAddress.resolved(item.screenshotUri, server: server), to: ImageAddress.cardPoster), width: width
            )
            Text(item.displayTitle).font(.app(.bodyMedium)).lineLimit(1)
        }
        .foregroundStyle(Color(Theme.current.palette.text))
        .frame(width: width)
        .padding(Layout.points(4))
    }
}
