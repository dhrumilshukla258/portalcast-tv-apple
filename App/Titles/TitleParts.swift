import PortalCastCore
import SwiftUI

// What a movie's and a series' page have in common (Android: ui/components/TitleDetails.kt,
// PeopleRow.kt, Backdrop.kt; ui/discover/TitleExtras.kt).

/// One muted line; nothing without text.
struct FactLine: View {
    let text: String
    let size: TextSize

    var body: some View {
        if !text.isEmpty {
            Text(text).font(.app(size)).foregroundStyle(Color(Theme.current.palette.textMuted)).lineLimit(1)
        }
    }
}

/// Tagline, then "PG-13  ·  Columbia Pictures  ·  The Dark Knight Collection".
struct DetailFacts: View {
    let item: MediaItem
    let details: TitleDetails?

    var body: some View {
        if let tagline = details?.tagline ?? item.tagline, !tagline.isEmpty {
            FactLine(text: tagline, size: .titleMedium).italic().padding(.top, Layout.points(10))
        }
        FactLine(text: TitlePageRules.facts(item: item, details: details), size: .bodyMedium).padding(.top, Layout.points(8))
    }
}

/// Overview and credits, cut short; OK opens all of it.
struct AboutBlock: View {
    let overview: String?
    let credits: [String]
    let hint: String
    let size: TextSize
    var creditLines = 1
    let onOpen: () -> Void

    var body: some View {
        let palette = Theme.current.palette
        if overview != nil || !credits.isEmpty {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    if let overview {
                        Text(overview).font(.app(size)).foregroundStyle(Color(palette.text)).lineLimit(3)
                            .padding(.bottom, Layout.points(8))
                    }
                    ForEach(credits, id: \.self) { credit in
                        Text(credit).font(.app(.bodySmall)).foregroundStyle(Color(palette.textMuted)).lineLimit(creditLines)
                    }
                    Text(hint).font(.app(.labelSmall)).foregroundStyle(Color(palette.textMuted)).padding(.top, Layout.points(6))
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Layout.points(6))
                .padding(.vertical, Layout.points(4))
            }
            .buttonStyle(QuietButtonStyle())
        }
    }
}

/// A title of "More Like This" is being looked up, or cannot be opened.
struct OpeningNotice: View {
    let state: TitleOpener.State

    var body: some View {
        let palette = Theme.current.palette
        if let text = state.isOpening ? Copy.Home.opening : state.error {
            Text(text)
                .font(.app(.bodyLarge))
                .foregroundStyle(Color(state.error == nil ? palette.text : palette.error))
                .padding(.horizontal, Layout.points(16))
                .padding(.vertical, Layout.points(8))
                .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: Layout.points(8)))
                .padding(Layout.points(24))
        }
    }
}

/// A heading and tiles side by side.
struct TileRow<Tiles: View>: View {
    let title: String
    @ViewBuilder let tiles: Tiles

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.app(.labelLarge, .medium)).foregroundStyle(Color(Theme.current.palette.textMuted))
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

struct PeopleRow: View {
    let credits: [TitlePageRules.Credit]
    let server: String?
    let onOpen: (PersonCredit) -> Void

    var body: some View {
        if !credits.isEmpty {
            TileRow(title: Copy.Title.castAndCrew) {
                ForEach(credits, id: \.self) { PersonButton(credit: $0, server: server, onOpen: onOpen) }
            }
        }
    }
}

/// Without an id there is no page to open, and nothing to press.
struct PersonButton: View {
    let credit: TitlePageRules.Credit
    let server: String?
    let onOpen: (PersonCredit) -> Void

    var body: some View {
        let tile = PersonTile(credit: credit, server: server)
        if credit.person.id == nil {
            tile
        } else {
            Button { onOpen(credit.person) } label: { tile }.buttonStyle(QuietButtonStyle(scale: 1.06))
        }
    }
}

struct SimilarRow: View {
    let extras: TitleExtras
    let server: String?

    var body: some View {
        if !extras.similar.isEmpty {
            TileRow(title: Copy.Title.moreLikeThis) {
                ForEach(extras.similar) { item in
                    Button { extras.opener.open(item) } label: { PosterTile(item: item, server: server) }
                        .buttonStyle(QuietButtonStyle(scale: 1.06))
                }
            }
        }
    }
}

/// The title's own lettering when there is one, else its name.
struct TitleHeading: View {
    let title: String
    let logo: String?
    /// The movie's page has room for more than the series' column.
    var isLarge = true
    @State private var picture: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        let size = CGSize(width: Layout.points(520), height: Layout.points(isLarge ? 120 : 96))
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
                    .frame(maxWidth: size.width, maxHeight: size.height, alignment: .leading)
                    .accessibilityLabel(title)
            } else {
                Text(title.isEmpty ? Copy.untitled : title)
                    .font(.app(isLarge ? .displaySmall : .headlineLarge))
                    .foregroundStyle(Color(Theme.current.palette.text))
                    .lineLimit(isLarge ? 2 : 3)
            }
        }
        .task(id: logo) {
            guard let logo else { return }
            picture = await ImageStore.shared.image(logo, pixels: CGSize(width: size.width * scale, height: size.height * scale))
        }
    }
}

/// The title's picture over the whole page, dimmed and faded into it.
struct Backdrop: View {
    let url: String?
    /// For a poster in a backdrop's place.
    var isBlurred = false
    @State private var picture: UIImage?

    var body: some View {
        let ground = Color(Theme.current.palette.background)
        ZStack {
            ground
            if let picture { Image(uiImage: picture).resizable().scaledToFill().blur(radius: isBlurred ? Layout.points(18) : 0).opacity(0.45) }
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

struct PersonTile: View {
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

struct PosterTile: View {
    let item: MediaItem
    let server: String?
    @State private var isOffline = IptvOffline.isOn

    var body: some View {
        let width = Layout.points(118)
        VStack(alignment: .leading, spacing: Layout.points(8)) {
            PosterPicture(
                url: ImageAddress.downsized(ImageAddress.resolved(item.screenshotUri, server: server), to: ImageAddress.cardPoster), width: width,
                radius: Theme.current.style.cards.posterCorner
            )
            Text(item.displayTitle).font(.app(.bodyMedium)).lineLimit(1)
        }
        .foregroundStyle(Color(Theme.current.palette.text))
        .frame(width: width)
        .padding(Layout.points(4))
        .opacity(isOffline && item.localBadge == nil ? IptvOffline.dimmed : 1)
        .onReceive(NotificationCenter.default.publisher(for: .iptvChanged)) { _ in isOffline = IptvOffline.isOn }
    }
}
