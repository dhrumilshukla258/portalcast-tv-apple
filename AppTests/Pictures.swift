import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

/// screens of this checkout, where the build service lists the pictures as outputs. It stays
/// between runs, so the last run's go first; UITests looks after its own ("ui-…").
private let pictureFolder = Result {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("screens")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for picture in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    where !picture.lastPathComponent.hasPrefix("ui-") {
        try FileManager.default.removeItem(at: picture)
    }
    return folder
}

/// Draws a window, checks its layout (LayoutCheck) and keeps the picture: in the test's result and as a file. A file that cannot be
/// written fails the test, with the reason.
@MainActor
func keepPicture(of window: UIWindow, _ name: String, in test: XCTestCase) throws {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    test.add(attachment)

    let folder = try pictureFolder.get()
    let problems = LayoutCheck.problems(in: window)
    XCTAssertTrue(problems.isEmpty, "\(name): \(problems.joined(separator: "; "))")
    try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    print("Pictures in \(folder.path): \(files)")
}

@MainActor
func makeWindow(showing controller: UIViewController) throws -> UIWindow {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    // Pages are drawn on the shell's ground, which a page alone does not have.
    window.backgroundColor = UIColor(Theme.current.palette.background)
    window.rootViewController = controller
    window.makeKeyAndVisible()
    return window
}
