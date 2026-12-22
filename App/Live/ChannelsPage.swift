import PortalCastCore
import UIKit

/// Every channel in TV order: number and name, OK plays. Groups, guide and favourites come with
/// Live TV's own step (docs/plan.md, M4).
final class ChannelsPage: UIViewController, ShellPage {
    private final class Cell: UICollectionViewCell {
        private let number = UILabel()
        private let name = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            contentView.layer.cornerRadius = Layout.points(12)
            number.font = .app(.labelLarge, .medium)
            number.textAlignment = .right
            name.font = .app(.titleMedium, .semibold)
            let row = UIStackView(arrangedSubviews: [number, name])
            row.spacing = Layout.points(16)
            row.frame = contentView.bounds.insetBy(dx: Layout.points(10), dy: 0)
            row.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(row)
            number.widthAnchor.constraint(equalToConstant: Layout.points(52)).isActive = true
            updateLook()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

        func show(_ channel: Channel) {
            number.text = channel.number.map(String.init)
            name.text = channel.displayName.isEmpty ? "Channel \(channel.id)" : channel.displayName
            accessibilityLabel = name.text
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            updateLook()
        }

        private func updateLook() {
            let palette = Theme.current.palette
            number.textColor = UIColor(palette.textMuted)
            name.textColor = UIColor(palette.text)
            contentView.backgroundColor = UIColor(isFocused ? FixedColor.glassFillFocused : FixedColor.glassFill)
            contentView.layer.borderColor = UIColor(isFocused ? palette.focus : FixedColor.glassBorder).cgColor
            contentView.layer.borderWidth = Layout.points(isFocused ? 3 : 1)
        }
    }

    private let app: AppEnvironment
    private let list: UICollectionView
    private let status = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.load() }
    private var channels: [Channel] = []

    init(app: AppEnvironment) {
        self.app = app
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = Layout.points(6)
        let side = Layout.points(Design.sidePadding)
        layout.sectionInset = UIEdgeInsets(top: Layout.points(8), left: side, bottom: Layout.points(32), right: side)
        layout.itemSize = CGSize(width: Layout.points(960) - 2 * side, height: Layout.points(72))
        list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func handleBack() -> Bool { false }

    var entrance: [any UIFocusEnvironment] { channels.isEmpty ? (retry.isHidden ? [] : [retry]) : [list] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { entrance }

    override func viewDidLoad() {
        super.viewDidLoad()
        list.frame = view.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.backgroundColor = .clear
        list.remembersLastFocusedIndexPath = true
        list.contentInsetAdjustmentBehavior = .never
        list.register(Cell.self, forCellWithReuseIdentifier: "channel")
        list.dataSource = self
        list.delegate = self
        view.addSubview(list)
        status.font = .app(.bodyLarge)
        status.textColor = UIColor(Theme.current.palette.textMuted)
        status.numberOfLines = 0
        status.textAlignment = .center
        let column = UIStackView(arrangedSubviews: [status, retry])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Layout.points(16)
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.7),
        ])
        load()
    }

    private func load() {
        retry.isHidden = true
        status.text = Copy.loading
        let portal = app.portal
        Task { [weak self] in
            do {
                let channels = try await portal.channels()
                self?.channels = channels
                self?.status.text = channels.isEmpty ? "No channels in this group." : nil
            } catch {
                self?.status.text = error.asApiError.panelMessage
                self?.retry.isHidden = false
            }
            self?.list.reloadData()
            // The shell leads Down into the page only when there is something in it.
            (self?.parent as? ShellViewController)?.pageChanged()
        }
    }
}

extension ChannelsPage: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, numberOfItemsInSection section: Int) -> Int { channels.count }

    func collectionView(_ list: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = list.dequeueReusableCell(withReuseIdentifier: "channel", for: path)
        (cell as? Cell)?.show(channels[path.item])
        return cell
    }

    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        let player = app.makePlayer(for: .live(channels[path.item], list: channels))
        navigationController?.pushViewController(player, animated: true)
    }
}
