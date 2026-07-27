import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Generates a QR code image from a string, entirely on-device with CoreImage — no network
/// and no third-party dependency. Used for the "scan to join" invite.
enum QRCodeGenerator {
    @MainActor
    static func image(from string: String, scale: CGFloat = 12) -> UIImage? {
        // A fresh CIContext per call: `CIContext` is not Sendable, so it can't be a shared
        // static under Swift 6 strict concurrency. QR generation happens once per invite
        // screen, so the cost is irrelevant.
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
