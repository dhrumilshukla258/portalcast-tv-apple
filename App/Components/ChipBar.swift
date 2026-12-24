import UIKit

/// Chips side by side that scroll when there are many. Focus comes to the picked one.
final class ChipBar: UIView {
    struct Entry {
        let title: String
        let symbolName: String?
        let isPicked: Bool
        let onSelect: () -> Void

        init(title: String, symbolName: String? = nil, isPicked: Bool, onSelect: @escaping () -> Void) {
            self.title = title
            self.symbolName = symbolName
            self.isPicked = isPicked
            self.onSelect = onSelect
        }
    }

    private let scroller = UIScrollView()
    private let row = UIStackView()
    private var chips: [PickChip] = []
    /// Set before the first `show`.
    var look = PickChip.Look.main

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroller.showsHorizontalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        row.spacing = Layout.points(10)
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(row)
        addSubview(scroller)
        let side = Layout.points(6)
        // As wide as its chips where the page leaves that open.
        let own = widthAnchor.constraint(equalTo: row.widthAnchor, constant: 2 * side)
        own.priority = .defaultHigh
        NSLayoutConstraint.activate([
            own,
            row.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor, constant: side),
            row.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor, constant: -side),
            row.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// The same titles keep their chips, and with them the focus.
    func show(_ entries: [Entry]) {
        if entries.map(\.title) != chips.map(\.title) {
            row.arrangedSubviews.forEach { $0.removeFromSuperview() }
            chips = entries.map { PickChip(title: $0.title, symbolName: $0.symbolName, look: look, onSelect: $0.onSelect) }
            chips.forEach(row.addArrangedSubview)
        }
        for (chip, entry) in zip(chips, entries) {
            chip.isPicked = entry.isPicked
            chip.onSelect = entry.onSelect
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { (chips.first(where: \.isPicked) ?? chips.first).map { [$0] } ?? [] }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroller.frame = bounds
    }
}
