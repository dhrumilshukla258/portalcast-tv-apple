import UIKit
import XCTest
@testable import PortalCast

/// What is in the app beside its code. The release for an Apple TV is looked at by scripts/tvos-archive.mjs.
@MainActor
final class BundleTests: XCTestCase {
    func testWhatAnUploadNeeds() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertNotNil((info["CFBundleIcons"] as? [String: Any])?["CFBundlePrimaryIcon"])
        XCTAssertEqual(info["ITSAppUsesNonExemptEncryption"] as? Bool, false)
        XCTAssertNotNil(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
    }

    /// Decoded as large as it is shown at most: 40 dp high.
    func testTheLogoIsNotLargerThanShown() throws {
        XCTAssertEqual(try XCTUnwrap(UIImage(named: "Logo")).size.height, Layout.points(40))
    }

    func testPicturesAreLetGoWhenMemoryIsShort() async {
        let store = ImageStore()
        let (address, size) = (DrawnPictures.address(width: 30, height: 45, 1), CGSize(width: 30, height: 45))
        let picture = await store.image(address, pixels: size)
        XCTAssertNotNil(picture)
        XCTAssertNotNil(store.ready(address, pixels: size))
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
        XCTAssertNil(store.ready(address, pixels: size))
    }
}
