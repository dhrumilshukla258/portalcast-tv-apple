import UIKit
import XCTest

/// target/screens of this checkout, where the build service lists the pictures as outputs. It stays
/// between runs, so the last run's go first; UITests looks after its own ("ui-…").
private let pictureFolder: URL = {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("target/screens")
    let old = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    for picture in old where !picture.lastPathComponent.hasPrefix("ui-") { try? FileManager.default.removeItem(at: picture) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}()

/// Draws a window and keeps the picture: in the test's result and as a file.
@MainActor
func keepPicture(of window: UIWindow, _ name: String, in test: XCTestCase) {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    test.add(attachment)

    // The simulator can write to the Mac's disk; where it cannot, the attachment is enough.
    try? image.pngData()?.write(to: pictureFolder.appendingPathComponent("\(name).png"))
}

@MainActor
func makeWindow(showing controller: UIViewController) throws -> UIWindow {
    _ = pictureFolder
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = controller
    window.makeKeyAndVisible()
    return window
}
