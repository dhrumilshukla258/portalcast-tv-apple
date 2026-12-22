import UIKit
import XCTest

/// Draws a window and keeps the picture: in the test's result, and as a file in target/screens of
/// this checkout, where the build service can list it as an output.
@MainActor
func keepPicture(of window: UIWindow, _ name: String, in test: XCTestCase, file: String = #filePath) {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    test.add(attachment)

    // The simulator can write to the Mac's disk; where it cannot, the attachment is enough.
    let folder = URL(fileURLWithPath: file).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("target/screens")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? image.pngData()?.write(to: folder.appendingPathComponent("\(name).png"))
}

@MainActor
func makeWindow(showing controller: UIViewController) throws -> UIWindow {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = controller
    window.makeKeyAndVisible()
    return window
}
