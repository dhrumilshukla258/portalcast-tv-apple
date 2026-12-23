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

/// Draws a window, checks its layout (LayoutCheck) and keeps the picture as a file. One that cannot be written fails the
/// test, with the reason.
@MainActor
func keepPicture(of window: UIWindow, _ name: String) throws {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let folder = try pictureFolder.get()
    let problems = LayoutCheck.problems(in: window)
    XCTAssertTrue(problems.isEmpty, "\(name): \(problems.joined(separator: "; "))")
    try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    print("Pictures in \(folder.path): \(files)")
}

/// Waits until nothing in the window has moved or come for 0.3 s and no picture is being loaded, at the longest `limit`. For a
/// page whose content is known to be there: one that still waits for the server is quiet too.
@MainActor
func settle(_ window: UIWindow, within limit: Duration) async throws {
    let clock = ContinuousClock()
    let end = clock.now + limit
    var last = look(of: window.layer)
    var since = clock.now
    while clock.now < end {
        try await Task.sleep(for: .milliseconds(50))
        let now = look(of: window.layer)
        if now != last || !ImageStore.shared.isIdle {
            last = now
            since = clock.now
        } else if clock.now - since >= .milliseconds(300) {
            return
        }
    }
}

/// Where every layer is at this moment of its animation, and what it shows.
@MainActor
private func look(of layer: CALayer) -> Int {
    var hasher = Hasher()
    func add(_ layer: CALayer) {
        let shown = layer.presentation() ?? layer
        for number in [shown.position.x, shown.position.y, shown.bounds.width, shown.bounds.height, shown.bounds.minX, shown.bounds.minY] {
            hasher.combine(number)
        }
        for number in [shown.transform.m11, shown.transform.m22, shown.transform.m41, shown.transform.m42] { hasher.combine(number) }
        hasher.combine(shown.opacity)
        hasher.combine(layer.isHidden)
        hasher.combine(layer.contents.map { ObjectIdentifier($0 as AnyObject) })
        layer.sublayers?.forEach(add)
    }
    add(layer)
    return hasher.finalize()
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
