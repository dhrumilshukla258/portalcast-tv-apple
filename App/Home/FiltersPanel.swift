import Observation
import PortalCastCore
import SwiftUI

/// What the open panel shows; the page keeps it up to date.
@MainActor
@Observable
final class FiltersState {
    var facets = DiscoverFacets()
    var filter = DiscoverFilter()
}

/// Filters: each kind with its value, then where titles come from. A pick applies at once and the panel
/// stays (Android: ui/discover/DiscoverFilters.kt FilterMenu, FilterDropdown).
struct FiltersPanel: View {
    private enum Spot: Hashable {
        case kind(FilterKind)
        case value(String?)
        case source(CatalogPlace)
        case clear
    }

    let state: FiltersState
    /// "movie", "series" or nil for both.
    let type: String?
    let onApply: (DiscoverFilter) -> Void
    let onSource: (CatalogPlace) -> Void
    let onClose: () -> Void
    @State private var open: FilterKind?
    /// Its values were open last: focus goes back to it.
    @State private var last: FilterKind?
    @FocusState private var focus: Spot?

    static func controller(
        state: FiltersState, type: String?, onApply: @escaping (DiscoverFilter) -> Void, onSource: @escaping (CatalogPlace) -> Void,
        onClose: @escaping () -> Void
    ) -> UIViewController {
        let controller = UIHostingController(rootView: FiltersPanel(state: state, type: type, onApply: onApply, onSource: onSource, onClose: onClose))
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        return controller
    }

    private var isAnySet: Bool { state.filter.activeCount > 0 }
    private var kinds: [FilterKind] { FilterKind.allCases.filter { !$0.options(in: state.facets).isEmpty } }

    var body: some View {
        SidePanel(title: open?.title ?? Copy.Home.filters, subtitle: subtitle, width: 460, onClose: goBack) {
            if let open { values(of: open) } else { menu }
        }
    }

    private var subtitle: String? {
        if let open { return open == .genre ? "OK once to include a genre, again to leave it out" : nil }
        return isAnySet ? "Picks apply at once" : nil
    }

    private func goBack() {
        if open == nil { onClose() } else { open = nil }
    }

    // MARK: Kinds

    private var menu: some View {
        let sources = CatalogPlace.sources(for: type)
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Layout.points(2)) {
                ForEach(kinds, id: \.self) { kind in
                    let value = state.filter.value(of: kind)
                    PanelRow(label: kind.title, value: value.map(kind.display) ?? "Any", isValueSet: value != nil, leadsOn: true) {
                        last = kind
                        open = kind
                    }
                    .focused($focus, equals: .kind(kind))
                }
                PanelSection(title: "Sources")
                ForEach(sources, id: \.self) { place in
                    PanelRow(label: type == nil ? place.title : place.name, detail: place.detail, leadsOn: true) { onSource(place) }
                        .focused($focus, equals: .source(place))
                }
                if isAnySet {
                    PanelRow(label: Copy.Home.clearFilters) {
                        // Its row goes with what it clears.
                        focus = kinds.first.map(Spot.kind)
                        onApply(DiscoverFilter(type: type))
                    }
                    .focused($focus, equals: .clear)
                    .padding(.top, Layout.points(12))
                }
            }
            .padding(.horizontal, Layout.points(6))
            .padding(.vertical, Layout.points(4))
        }
        .task { focus = (last ?? kinds.first).map(Spot.kind) ?? sources.first.map(Spot.source) }
    }

    // MARK: Values

    private func values(of kind: FilterKind) -> some View {
        let options = kind.options(in: state.facets)
        return ScrollViewReader { scroller in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: Layout.points(2)) {
                    PanelRow(label: "Any", isSelected: state.filter.value(of: kind) == nil) { pick(kind, nil) }
                        .focused($focus, equals: .value(nil))
                    ForEach(options, id: \.value) { option in
                        row(option, of: kind)
                            .focused($focus, equals: .value(option.value))
                    }
                }
                .padding(.horizontal, Layout.points(6))
                .padding(.vertical, Layout.points(4))
            }
            .task {
                let picked = options.first { isIn($0.value, kind) || isOut($0.value, kind) }?.value
                if let picked {
                    // A row far down exists only once it was scrolled to.
                    scroller.scrollTo(picked, anchor: .center)
                    try? await Task.sleep(for: .milliseconds(50))
                }
                focus = .value(picked)
            }
        }
    }

    private func row(_ option: FacetValue, of kind: FilterKind) -> some View {
        let out = isOut(option.value, kind)
        let name = kind.display(option.value)
        return PanelRow(
            label: out ? "Not \(name)" : name, value: option.count > 0 ? option.count.formatted(.number.locale(Locale(identifier: "en_US"))) : nil,
            isSelected: isIn(option.value, kind), symbol: out ? "nosign" : nil
        ) {
            if kind == .genre {
                var filter = state.filter
                filter.cycle(genre: option.value)
                onApply(filter)
            } else {
                pick(kind, option.value)
            }
        }
    }

    private func isIn(_ value: String, _ kind: FilterKind) -> Bool {
        kind == .genre ? state.filter.genres.contains(value) : state.filter.value(of: kind) == value
    }

    private func isOut(_ value: String, _ kind: FilterKind) -> Bool { kind == .genre && state.filter.notGenres.contains(value) }

    /// Genres stay open, as several can be set.
    private func pick(_ kind: FilterKind, _ value: String?) {
        onApply(state.filter.with(kind, value))
        if kind != .genre { open = nil }
    }
}
