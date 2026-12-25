import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins

public enum QRCode {
    /// Renders `text` as a QR code with each module exactly `moduleSize` pixels,
    /// so it stays sharp when shown with interpolation off.
    public static func image(for text: String, moduleSize: Int = 8) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage else { return nil }
        let scaled = out.transformed(by: CGAffineTransform(scaleX: CGFloat(moduleSize), y: CGFloat(moduleSize)))
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(scaled, from: scaled.extent)
    }
}
