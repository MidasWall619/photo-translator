import UIKit

// Swift side of engine/include/pt/pt.h. Shapes mirror the JSON it returns.

struct EngineBlock: Decodable, Hashable {
    let text: String
    let confidence: Float
    let box: [Float]          // x0, y0, x1, y1 in image pixels
    let vertical: Bool
    let lines: [Int]

    var rect: CGRect {
        guard box.count == 4 else { return .zero }
        return CGRect(x: CGFloat(box[0]), y: CGFloat(box[1]), width: CGFloat(box[2] - box[0]), height: CGFloat(box[3] - box[1]))
    }
}

struct Fitted: Decodable {
    var lines: [String] = []
    var size: Float = 0
    var rotated = false
    var fits = false
}

struct Warnings: Decodable, Hashable {
    let missingNumbers: [String]
    let repeats: Bool
    let tooLong: Bool
    let any: Bool

    var descriptions: [String] {
        var out: [String] = []
        if !missingNumbers.isEmpty { out.append("Numbers changed or missing: \(missingNumbers.joined(separator: ", "))") }
        if repeats { out.append("The translation repeats itself") }
        if tooLong { out.append("The translation is much longer than the original") }
        return out
    }
}

struct RuneLetter: Decodable, Hashable {
    let source: String
    let readings: [String]
}

struct RuneReading: Decodable {
    let plain: String
    let letters: [RuneLetter]
}

struct EngineLanguage: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let readers: [String]
    let translators: [String]
    let experimental: Bool
}

/// One line as a reader saw it, in image pixels with the top left at 0, 0.
struct ReadLine {
    var text: String
    var confidence: Float
    var rect: CGRect
}

/// Pixels the engine can look at: 4 bytes each, R G B A.
struct RGBAImage {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let pixels: [UInt8]

    init?(_ image: CGImage) {
        let w = image.width, h = image.height, row = w * 4
        var data = [UInt8](repeating: 0, count: row * h)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        width = w
        height = h
        bytesPerRow = row
        pixels = data
    }
}

enum Engine {
    private static func take<T: Decodable>(_ type: T.Type, _ json: UnsafeMutablePointer<CChar>?) -> T? {
        guard let json else { return nil }
        defer { pt_free(json) }
        return try? JSONDecoder().decode(T.self, from: Data(String(cString: json).utf8))
    }

    private static func box(_ r: CGRect) -> pt_box {
        pt_box(x0: Float(r.minX), y0: Float(r.minY), x1: Float(r.maxX), y1: Float(r.maxY))
    }

    /// Joins lines into sentences before they are translated.
    static func group(_ lines: [ReadLine]) -> [EngineBlock] {
        let texts = lines.map { strdup($0.text) }
        defer { texts.forEach { free($0) } }
        var input = zip(lines, texts).map { line, text in
            pt_line(text: UnsafePointer(text), confidence: line.confidence, box: box(line.rect))
        }
        let count = input.count
        return take([EngineBlock].self, pt_group_lines(&input, count)) ?? []
    }

    /// The sign's paper and ink, kept readable.
    static func colours(of image: RGBAImage, in rect: CGRect) -> (paper: UIColor, ink: UIColor) {
        let c = image.pixels.withUnsafeBufferPointer { buffer in
            pt_sign_colours(buffer.baseAddress, Int32(image.width), Int32(image.height), image.bytesPerRow, box(rect))
        }
        return (UIColor(c.paper), UIColor(c.ink))
    }

    /// Wraps and sizes a translation to fit a box, in the same units as the box.
    static func fit(_ text: String, in size: CGSize, minSize: CGFloat) -> Fitted {
        let measure: pt_measure = { text, size, _ in
            guard let text else { return 0 }
            let attributes: [NSAttributedString.Key: Any] = [.font: Painter.font(size: CGFloat(size))]
            return Float((String(cString: text) as NSString).size(withAttributes: attributes).width)
        }
        return take(Fitted.self, pt_fit_text(text, Float(size.width), Float(size.height), Float(minSize), measure, nil)) ?? Fitted()
    }

    static func check(source: String, translation: String) -> Warnings? {
        take(Warnings.self, pt_check_translation(source, translation))
    }

    static func readRunes(_ text: String) -> RuneReading? {
        take(RuneReading.self, pt_read_runes(text))
    }

    static let languages: [EngineLanguage] = take([EngineLanguage].self, pt_languages()) ?? []
}

extension UIColor {
    convenience init(_ c: pt_rgb) {
        self.init(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
}
