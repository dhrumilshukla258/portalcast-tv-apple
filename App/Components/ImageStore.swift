import ImageIO
import PortalCastCore
import UIKit

/// Pictures by address, decoded at the size they are shown in and off the main thread. The files
/// stay on disk, the decoded ones in memory up to a limit.
@MainActor
final class ImageStore {
    static let shared = ImageStore()

    /// A first guess, to be measured (docs/plan.md).
    private static let memoryLimit = 60 << 20

    private let decoded = NSCache<NSString, UIImage>()
    private let session: URLSession
    private var underWay: [String: Task<UIImage?, Never>] = [:]

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 200 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpCookieStorage = nil
        configuration.httpMaximumConnectionsPerHost = 6
        #if DEBUG
        configuration.protocolClasses = [DrawnPictures.self] + (configuration.protocolClasses ?? [])
        #endif
        session = URLSession(configuration: configuration)
        decoded.totalCostLimit = Self.memoryLimit
        // tvOS asks for memory before it closes the app. What is on screen stays, the rest is read from disk again.
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.decoded.removeAllObjects() }
        }
    }

    private static func key(_ url: String, _ size: CGSize) -> String { "\(Int(size.width))x\(Int(size.height)) \(url)" }

    /// The picture if it is in memory already.
    func ready(_ url: String, pixels: CGSize) -> UIImage? { decoded.object(forKey: Self.key(url, pixels) as NSString) }

    /// Nothing is being loaded.
    var isIdle: Bool { underWay.isEmpty }

    /// nil when it cannot be had. `pixels`: the size it fills.
    func image(_ url: String, pixels: CGSize) async -> UIImage? {
        let key = Self.key(url, pixels)
        if let image = decoded.object(forKey: key as NSString) { return image }
        if let running = underWay[key] { return await running.value }
        guard let address = URL(string: url) else { return nil }
        let session = session
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let (data, response) = try? await session.data(from: address),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return ImageStore.decode(data, filling: pixels)
        }
        underWay[key] = task
        let image = await task.value
        underWay[key] = nil
        if let image {
            decoded.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height) * 4)
        }
        return image
    }

    nonisolated static func decode(_ data: Data, filling size: CGSize) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = facts[kCGImagePropertyPixelHeight] as? CGFloat, width > 0, height > 0 else { return nil }
        // The longer side when the picture just covers `size`; never larger than it is.
        let scale = min(max(size.width / width, size.height / height), 1)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: (max(width, height) * scale).rounded(.up),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// An image view that shows the picture of one address; another address, or none, replaces it.
final class RemoteImageView: UIImageView {
    private var url: String?
    private var loading: Task<Void, Never>?

    /// `size` in points. `delay`: how long it has to stay wanted before it is loaded. `onResult`:
    /// whether there is a picture.
    func show(_ url: String?, size: CGSize, fade: TimeInterval = 0, delay: Duration = .zero, onResult: ((Bool) -> Void)? = nil) {
        if url == self.url, image != nil || loading != nil { return }
        loading?.cancel()
        loading = nil
        self.url = url
        guard let url else {
            image = nil
            onResult?(false)
            return
        }
        let scale = max(traitCollection.displayScale, 1)
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        if let ready = ImageStore.shared.ready(url, pixels: pixels) {
            set(ready, fade: fade)
            onResult?(true)
            return
        }
        if fade == 0 { image = nil }
        loading = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let image = await ImageStore.shared.image(url, pixels: pixels)
            guard let self, !Task.isCancelled, self.url == url else { return }
            self.loading = nil
            self.set(image, fade: fade)
            onResult?(image != nil)
        }
    }

    private func set(_ image: UIImage?, fade: TimeInterval) {
        guard fade > 0 else {
            self.image = image
            return
        }
        UIView.transition(with: self, duration: fade, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.image = image
        }
    }
}
