import UIKit

/// Paints translations over the photo, in the sign's own colours.
enum Painter {
    static func font(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .semibold) }

    static func paint(_ photo: UIImage, lines: [PaintedLine]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1    // one point per photo pixel, the units the engine works in
        let minSize = max(10, min(photo.size.width, photo.size.height) / 90)
        return UIGraphicsImageRenderer(size: photo.size, format: format).image { context in
            photo.draw(at: .zero)
            for line in lines {
                guard let translation = line.translation, translation != line.block.text else { continue }
                draw(translation, over: line, minSize: minSize, in: context.cgContext)
            }
        }
    }

    private static func draw(_ text: String, over line: PaintedLine, minSize: CGFloat, in cg: CGContext) {
        let area = patch(for: line.block.rect)
        let fitted = Engine.fit(text, in: area.size, minSize: minSize)
        guard fitted.fits else { return }    // too small to read: it stays in the line list only
        drawPatch(fitted, in: area, paper: line.paper, ink: line.ink, in: cg)
    }

    /// The area painted over a line: a little larger, to cover ascenders and descenders.
    static func patch(for rect: CGRect) -> CGRect {
        let pad = max(2, rect.height * 0.12)
        return rect.insetBy(dx: -pad, dy: -pad)
    }

    /// Paints the paper colour over the original words, then the fitted translation.
    /// `cg` must have UIKit's top left origin.
    static func drawPatch(_ fitted: Fitted, in area: CGRect, paper: UIColor, ink: UIColor, outline: UIColor? = nil, dashed: Bool = false, in cg: CGContext) {
        let corner = min(area.height, area.width) * 0.12
        let shape = CGPath(roundedRect: area, cornerWidth: corner, cornerHeight: corner, transform: nil)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setFillColor(paper.cgColor)
        cg.addPath(shape)
        cg.fillPath()
        if let outline {
            cg.setStrokeColor(outline.cgColor)
            cg.setLineWidth(max(2, area.height * 0.04))
            if dashed { cg.setLineDash(phase: 0, lengths: [area.height * 0.15, area.height * 0.1]) }
            cg.addPath(shape)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
        }
        guard fitted.fits, !fitted.lines.isEmpty else { return }

        let font = font(size: CGFloat(fitted.size))
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        var box = area
        if fitted.rotated {    // a quarter turn clockwise, for tall narrow signs
            cg.translateBy(x: area.maxX, y: area.minY)
            cg.rotate(by: .pi / 2)
            box = CGRect(x: 0, y: 0, width: area.height, height: area.width)
        }
        UIGraphicsPushContext(cg)
        defer { UIGraphicsPopContext() }
        let lineHeight = CGFloat(fitted.size) * 1.14
        var y = box.minY + (box.height - lineHeight * CGFloat(fitted.lines.count)) / 2
        for text in fitted.lines {
            let s = text as NSString
            let width = s.size(withAttributes: attributes).width
            s.draw(at: CGPoint(x: box.minX + (box.width - width) / 2, y: y + (lineHeight - font.lineHeight) / 2), withAttributes: attributes)
            y += lineHeight
        }
    }
}

extension UIImage {
    /// Upright, at most `maxSide` pixels across, one pixel per point.
    func upright(maxSide: CGFloat = 3000) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let shrink = min(1, maxSide / max(pixels.width, pixels.height))
        let target = CGSize(width: (pixels.width * shrink).rounded(), height: (pixels.height * shrink).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
