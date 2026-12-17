import CoreVideo
import UIKit

/// One translation to paint over a live frame, in that frame's pixels.
struct OverlayItem {
    var rect: CGRect
    var text: String
    var paper: UIColor
    var ink: UIColor
    var warn: Bool       // a number changed, or the translation looks wrong
    var unsure: Bool     // the reader wasn't sure of the original
}

/// Paints translations straight into camera frames, so what you see, what is
/// recorded and what is photographed are the same picture. Use it from one
/// queue only.
final class OverlayCompositor {
    private var layouts: [String: Fitted] = [:]

    func draw(_ items: [OverlayItem], on buffer: CVPixelBuffer) {
        guard !items.isEmpty else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        cg.translateBy(x: 0, y: CGFloat(h))    // UIKit's top left origin
        cg.scaleBy(x: 1, y: -1)
        let minSize = max(12, CGFloat(min(w, h)) / 70)
        for item in items {
            // Whole pixels, so the text doesn't shimmer as the box settles.
            let area = Painter.patch(for: item.rect).integral
            let fitted = layout(item.text, in: area.size, minSize: minSize)
            let outline: UIColor? = item.warn || item.unsure ? .systemOrange : nil
            Painter.drawPatch(fitted, in: area, paper: item.paper, ink: item.ink, outline: outline, dashed: item.unsure, in: cg)
        }
    }

    /// Fitting measures text many times, too slow for every frame, so layouts
    /// are kept by text and size rounded to 4 pixels.
    private func layout(_ text: String, in size: CGSize, minSize: CGFloat) -> Fitted {
        let key = "\(Int(size.width / 4))x\(Int(size.height / 4))|\(text)"
        if let known = layouts[key] { return known }
        if layouts.count > 400 { layouts.removeAll() }
        let fitted = Engine.fit(text, in: size, minSize: minSize)
        layouts[key] = fitted
        return fitted
    }
}

extension CVPixelBuffer {
    /// A copy of a BGRA frame as a CGImage, taken before anything is painted on it.
    func snapshot() -> CGImage? {
        CVPixelBufferLockBaseAddress(self, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(self, .readOnly) }
        let w = CVPixelBufferGetWidth(self), h = CVPixelBufferGetHeight(self), row = CVPixelBufferGetBytesPerRow(self)
        guard let base = CVPixelBufferGetBaseAddress(self),
              let provider = CGDataProvider(data: Data(bytes: base, count: row * h) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
