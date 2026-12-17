import Foundation
import Translation
import Vision

/// Apple's own on-device reader and translator, used until the Mac contest
/// picks the real models (README, phase 1). Both run offline: Apple's language
/// packs download once, then work with Wi-Fi off.
enum StandIns {
    static let readerName = "Apple Vision (stand-in)"
    static let translatorName = "Apple Translation (stand-in)"

    /// Vision's codes for each engine language. Latin and Old Norse are read as
    /// Roman letters; hieroglyphs have no stand-in.
    private static let visionCodes: [String: [String]] = [
        "spanish": ["es-ES"], "german": ["de-DE"], "french": ["fr-FR"], "latin": ["en-US"],
        "russian": ["ru-RU"], "old-norse": ["en-US"], "greek": ["el-GR"], "ancient-greek": ["el-GR"],
        "hebrew": ["he-IL"], "chinese": ["zh-Hans", "zh-Hant"], "japanese": ["ja-JP"],
        "korean": ["ko-KR"], "hindi": ["hi-IN"],
    ]

    /// Apple Translation's codes. Missing means no stand-in translator.
    private static let translationCodes: [String: String] = [
        "spanish": "es", "german": "de", "french": "fr", "russian": "ru", "greek": "el",
        "hebrew": "he", "chinese": "zh-Hans", "japanese": "ja", "korean": "ko", "hindi": "hi",
    ]

    /// Languages Apple can translate into. The app's own target list.
    static let targets = ["en", "es", "fr", "de", "it", "pt", "nl", "pl", "ru", "uk", "tr", "ar",
                          "hi", "ja", "ko", "zh-Hans", "th", "vi", "id"]

    private static let visionSupported: Set<String> = {
        Set((try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? [])
    }()

    /// nil when Vision can't read this language. Empty means detect it.
    static func readerLanguages(for id: String?) -> [String]? {
        guard let id else { return [] }
        guard let codes = visionCodes[id] else { return nil }
        let usable = codes.filter(visionSupported.contains)
        return usable.isEmpty ? nil : usable
    }

    /// Whether Vision should fix up words with its dictionary. Off for languages
    /// it would "correct" into something modern.
    static func correctsWords(for id: String?) -> Bool {
        !["latin", "old-norse", "ancient-greek"].contains(id ?? "")
    }

    static func translationLanguage(for id: String?) -> Locale.Language? {
        guard let id, let code = translationCodes[id] else { return nil }
        return Locale.Language(identifier: code)
    }

    static func canTranslate(_ id: String?) -> Bool { id == nil || translationCodes[id!] != nil }

    static func status(from id: String, to target: String) async -> LanguageAvailability.Status {
        guard let source = translationLanguage(for: id) else { return .unsupported }
        return await LanguageAvailability().status(from: source, to: Locale.Language(identifier: target))
    }

    static func displayName(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }
}

/// Reads text with Apple Vision. Results are in image pixels, top left at 0, 0.
struct VisionReader {
    var languages: [String] = []       // empty: detect
    var correctWords = true
    /// Smallest text it looks for, as a share of the image height. Vision's
    /// default of 1/32 skips the small print on menus, so photos go lower.
    var smallestText: Float = 1.0 / 32

    /// Blocking. Call it off the main thread.
    func recognize(_ image: CGImage) throws -> [ReadLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correctWords
        request.minimumTextHeight = smallestText
        if languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = languages
        }
        try VNImageRequestHandler(cgImage: image).perform([request])
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return (request.results ?? []).compactMap { observation -> ReadLine? in
            guard let best = observation.topCandidates(1).first else { return nil }
            let b = observation.boundingBox    // 0 to 1, bottom left origin
            return ReadLine(text: best.string, confidence: best.confidence,
                            rect: CGRect(x: b.minX * w, y: (1 - b.maxY) * h, width: b.width * w, height: b.height * h))
        }
    }

    /// Reads a photo carefully: the whole page, then each doubtful line again
    /// on its own, close up, keeping whichever reading the reader trusts more.
    func readPhoto(_ image: CGImage) async throws -> [ReadLine] {
        try await Task.detached(priority: .userInitiated) {
            var lines = try recognize(image)
            let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            for i in lines.indices where lines[i].confidence < 0.8 {
                let r = lines[i].rect
                let crop = r.insetBy(dx: -r.height * 0.5, dy: -r.height * 0.6).intersection(bounds).integral
                guard !crop.isEmpty, let piece = image.cropping(to: crop) else { continue }
                var close = self
                close.smallestText = 0.2
                guard let again = try? close.recognize(piece), again.count == 1, let better = again.first,
                      better.confidence > lines[i].confidence,
                      Engine.similarity(better.text, lines[i].text) > 0.5 else { continue }
                lines[i].text = better.text
                lines[i].confidence = better.confidence
            }
            return lines
        }.value
    }
}
