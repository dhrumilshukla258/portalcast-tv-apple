import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class ListSourceTests: XCTestCase {
    /// Each card that comes on screen asks for more at once, as the end of a row does.
    private final class Pages: NSObject, UICollectionViewDelegate {
        var count = 3
        var onNearEnd: (() -> Void)?

        func collectionView(_ list: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
            guard path.item == count - 1, count < 12 else { return }
            count += 3
            onNearEnd?()
        }
    }

    func testAPageThatComesWhileTheLastOneIsPutIn() throws {
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 100, height: 100)
        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1900, height: 900), collectionViewLayout: layout)
        let page = UIViewController()
        page.view.addSubview(list)
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        let cell = UICollectionView.CellRegistration<UICollectionViewCell, Int> { _, _, _ in }
        let source = ListSource<Int, Int>(collectionView: list) { $0.dequeueConfiguredReusableCell(using: cell, for: $1, item: $2) }
        let pages = Pages()
        list.delegate = pages
        func show() {
            var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
            snapshot.appendSections([0])
            snapshot.appendItems(Array(0..<pages.count))
            source.show(snapshot)
        }
        pages.onNearEnd = show
        list.layoutIfNeeded()
        show()
        list.layoutIfNeeded()
        XCTAssertEqual(source.snapshot().numberOfItems, 12, "every page came in, the newest last")
        XCTAssertEqual(list.visibleCells.count, 12)
    }
}
