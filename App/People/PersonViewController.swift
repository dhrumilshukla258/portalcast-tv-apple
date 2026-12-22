import PortalCastCore
import UIKit

/// A person: photo, what is known of them, and their titles here with what they did in each (Android:
/// ui/person/PersonScreen.kt).
final class PersonViewController: UIViewController {
    private static let columns = 4
    private static let bioLines = 6

    private let id: Int
    private let app: AppEnvironment
    private let server: String?
    private let opener: TitleOpener
    private var person: PersonPage?
    private var problem: String?
    private var isLoading = false

    private let photo = RemoteImageView(frame: .zero)
    private let initials = UILabel()
    private let name = UILabel()
    private let facts = UILabel()
    private let biography = UILabel()
    private let column = UIStackView()
    private let status = UILabel()
    private let notice = PillLabel()
    private lazy var readMore = ActionButton(title: "Read more") { [weak self] in self?.readAll() }
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.readPerson() }
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: PosterGridLayout.make(columns: PersonViewController.columns, gap: 20, leading: 8, trailing: 8, titleLines: 2))
    private var source: ListSource<Int, PersonTitle>?
    private var lastFocused: PersonTitle?
    private var between: FocusStrip?
    private var picker: UIViewController?

    init(id: Int, app: AppEnvironment, server: String?, onOpen: @escaping (MediaItem) -> Void) {
        self.id = id
        self.app = app
        self.server = server
        opener = TitleOpener(api: app.portal)
        super.init(nibName: nil, bundle: nil)
        opener.onOpen = onOpen
        opener.onChange = { [weak self] in self?.updateOpening() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        view.backgroundColor = UIColor(palette.background)
        let size = Layout.points(160)
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerRadius = size / 2
        initials.font = .app(.headlineLarge)
        initials.textColor = UIColor(palette.textMuted)
        initials.textAlignment = .center
        initials.backgroundColor = UIColor(palette.surface)
        initials.layer.cornerRadius = size / 2
        initials.clipsToBounds = true
        name.font = .app(.headlineMedium)
        name.textColor = UIColor(palette.text)
        name.numberOfLines = 2
        facts.font = .app(.bodyMedium)
        facts.textColor = UIColor(palette.textMuted)
        facts.numberOfLines = 0
        biography.font = .app(.bodyMedium)
        biography.textColor = UIColor(palette.text)
        biography.numberOfLines = Self.bioLines
        initials.addSubview(photo)
        photo.frame = CGRect(x: 0, y: 0, width: size, height: size)
        column.axis = .vertical
        column.alignment = .leading
        for v in [initials, name, facts, biography, readMore] as [UIView] { column.addArrangedSubview(v) }
        column.setCustomSpacing(Layout.points(16), after: initials)
        column.setCustomSpacing(Layout.points(6), after: name)
        column.setCustomSpacing(Layout.points(14), after: facts)
        column.setCustomSpacing(Layout.points(12), after: biography)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        notice.font = .app(.bodyLarge)
        notice.backgroundColor = UIColor(palette.surface)
        notice.layer.cornerRadius = Layout.points(8)
        notice.clipsToBounds = true
        list.backgroundColor = .clear
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.delegate = self
        for v in [list, column, status, retry, notice] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let (left, width, top) = (Layout.points(56), Layout.points(320), Layout.points(40))
        NSLayoutConstraint.activate([
            initials.widthAnchor.constraint(equalToConstant: size),
            initials.heightAnchor.constraint(equalToConstant: size),
            column.topAnchor.constraint(equalTo: page.topAnchor, constant: top),
            column.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: left),
            column.widthAnchor.constraint(equalToConstant: width),
            list.topAnchor.constraint(equalTo: page.topAnchor, constant: top),
            list.leadingAnchor.constraint(equalTo: column.trailingAnchor, constant: Layout.points(24)),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.points(32)),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            status.topAnchor.constraint(equalTo: page.topAnchor, constant: top),
            status.leadingAnchor.constraint(equalTo: list.leadingAnchor, constant: Layout.points(8)),
            status.trailingAnchor.constraint(lessThanOrEqualTo: list.trailingAnchor),
            retry.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Layout.points(16)),
            retry.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            notice.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.points(24)),
            notice.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(24)),
        ])
        let edge: UIView = column
        between = FocusStrip(in: page) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: edge.trailingAnchor, constant: Layout.points(10)),
                guide.widthAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.topAnchor.constraint(equalTo: page.topAnchor),
                guide.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            ]
        }
        let server = server
        let poster = UICollectionView.CellRegistration<PosterCell, PersonTitle> { cell, _, title in
            cell.titleLines = 2
            cell.show(title.item, server: server, detail: title.line)
            cell.setPictures(shown: true)
        }
        source = ListSource<Int, PersonTitle>(collectionView: list) { list, path, title in
            list.dequeueConfiguredReusableCell(using: poster, for: path, item: title)
        }
        updateOpening()
        readPerson()
    }

    private func readPerson() {
        guard !isLoading else { return }
        isLoading = true
        problem = nil
        update()
        Task {
            do { person = try await app.portal.person(id) } catch { problem = error.asApiError.panelMessage }
            isLoading = false
            update()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }

    // MARK: Drawing

    private func update() {
        let palette = Theme.current.palette
        column.isHidden = person == nil
        if let person {
            let info = person.person
            initials.text = info.name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
            photo.show(ImageAddress.resolved(info.photo?.replacingOccurrences(of: "/w185/", with: "/w342/"), server: server), size: photo.bounds.size)
            name.text = info.name
            facts.text = person.facts.joined(separator: "\n")
            biography.text = info.biography
            biography.isHidden = info.biography == nil
            var seen: Set<PersonTitle> = []
            var snapshot = NSDiffableDataSourceSnapshot<Int, PersonTitle>()
            snapshot.appendSections([0])
            snapshot.appendItems(person.credits.filter { seen.insert($0).inserted })
            source?.show(snapshot)
        }
        status.text = problem ?? (isLoading ? Copy.loading : person?.credits.isEmpty == true ? "Nothing of theirs in the catalog yet." : nil)
        status.textColor = UIColor(problem == nil ? palette.textMuted : palette.error)
        status.isHidden = status.text == nil
        retry.isHidden = problem == nil
        readMore.isHidden = !isCut
        updateStrip()
    }

    /// The text has more lines than are shown.
    private var isCut: Bool {
        guard let text = biography.text, !text.isEmpty else { return false }
        let room = CGSize(width: Layout.points(320), height: .greatestFiniteMagnitude)
        let font = UIFont.app(.bodyMedium)
        let height = (text as NSString).boundingRect(with: room, options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
        return height > font.lineHeight * CGFloat(Self.bioLines) + 1
    }

    private func readAll() {
        guard let info = person?.person, let text = info.biography else { return }
        present(ReadMoreViewController(title: info.name, text: text), animated: true)
    }

    private func updateOpening() {
        let state = opener.state
        let palette = Theme.current.palette
        notice.text = state.isOpening ? Copy.Home.opening : state.error
        notice.textColor = UIColor(state.error == nil ? palette.text : palette.error)
        notice.isHidden = notice.text == nil
        guard let versions = state.versions else {
            picker?.dismiss(animated: true)
            picker = nil
            return
        }
        guard picker == nil else { return }
        let picker = VersionPicker.controller(
            versions: versions, server: server, onPick: { [weak self] in self?.opener.pick($0) },
            onDismiss: { [weak self] in self?.opener.dismissVersions() }
        )
        self.picker = picker
        present(picker, animated: true)
    }

    // MARK: Focus

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if !retry.isHidden { return [retry] }
        return person?.credits.isEmpty == false ? [list] : [readMore]
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    private var isLeaving = false

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent else { return }
        isLeaving = true
        between?.lead(to: [])
    }

    /// Between the titles and "Read more", which lies level with nothing.
    private func updateStrip() {
        if isLeaving { return }
        if list.pathInFocus != nil {
            between?.lead(to: readMore.isHidden ? [] : [readMore])
        } else {
            between?.lead(to: person?.credits.isEmpty == false ? [list] : [])
        }
    }
}

extension PersonViewController: UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        if let title = source?.itemIdentifier(for: path) { opener.open(title.item) }
    }

    func indexPathForPreferredFocusedView(in list: UICollectionView) -> IndexPath? {
        if let lastFocused, let path = source?.indexPath(for: lastFocused) { return path }
        return person?.credits.isEmpty == false ? IndexPath(item: 0, section: 0) : nil
    }

    func collectionView(_ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let title = source?.itemIdentifier(for: path) { lastFocused = title }
    }
}
