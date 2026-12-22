import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// `text` as a QR code on a white card, made on the device.
struct QRCode: View {
    let size: CGFloat
    private let image: CGImage?

    init(text: String, size: CGFloat) {
        self.size = size
        image = Self.image(of: text)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Layout.points(12)).fill(.white)
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .padding(Layout.points(10))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("QR code")
    }

    /// One pixel a module.
    static func image(of text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }
        return CIContext().createCGImage(code, from: code.extent)
    }
}
