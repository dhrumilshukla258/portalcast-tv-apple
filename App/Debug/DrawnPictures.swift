#if DEBUG
import UIKit

/// Pictures for the tests, drawn here in place of a download: "http://pictures.invalid/300x450/3"
/// is that size, and the last number picks the colours. Not part of a release build.
final class DrawnPictures: URLProtocol {
    static func address(width: Int, height: Int, _ number: Int) -> String { "http://pictures.invalid/\(width)x\(height)/\(number)" }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == "pictures.invalid" }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let data = Self.draw(url),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// Two colours into each other, and a circle to see whether it is cut or stretched.
    private static func draw(_ url: URL) -> Data? {
        let parts = url.pathComponents.dropFirst()
        let size = (parts.first ?? "").split(separator: "x").compactMap { Int($0) }
        guard size.count == 2, let number = parts.last.flatMap({ Int($0) }), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: size[0], height: size[1], bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let (width, height) = (CGFloat(size[0]), CGFloat(size[1]))
        let hue = CGFloat(number * 37 % 100) / 100
        let colors = [
            UIColor(hue: hue, saturation: 0.7, brightness: 0.35, alpha: 1).cgColor,
            UIColor(hue: hue, saturation: 0.5, brightness: 0.85, alpha: 1).cgColor,
        ]
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { return nil }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let side = min(width, height) / 2
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.25)
        context.fillEllipse(in: CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side))
        return context.makeImage().flatMap { UIImage(cgImage: $0).pngData() }
    }
}
#endif
