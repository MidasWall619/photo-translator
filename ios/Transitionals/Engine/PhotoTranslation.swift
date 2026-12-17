import SwiftUI
import Translation

/// One sentence on the photo: what was read, what it became, and its colours.
struct PaintedLine: Identifiable, Hashable {
    let id: Int
    let block: EngineBlock
    var translation: String?
    var detectedLanguage: String?
    var warnings: Warnings?
    var paper: UIColor
    var ink: UIColor

    var lowConfidence: Bool { block.confidence < 0.5 }
}

/// Photo in, painted photo out: read, group, translate, check, paint.
@MainActor
final class PhotoTranslation: ObservableObject {
    enum Stage: Equatable { case reading, translating, done, failed(String) }

    let photo: UIImage
    let sourceID: String?    // nil: detect it
    let target: String

    @Published private(set) var lines: [PaintedLine] = []
    @Published private(set) var stage: Stage = .reading
    @Published private(set) var painted: UIImage?
    @Published private(set) var note: String?
    @Published var configuration: TranslationSession.Configuration?

    init(photo: UIImage, sourceID: String?, target: String) {
        self.photo = photo.upright()
        self.sourceID = sourceID
        self.target = target
    }

    var sourceName: String {
        guard let sourceID else { return "Detect" }
        return Engine.languages.first { $0.id == sourceID }?.name ?? sourceID
    }

    func start() async {
        guard stage == .reading, lines.isEmpty, let image = photo.cgImage else { return }
        guard let readerLanguages = StandIns.readerLanguages(for: sourceID) else {
            stage = .failed("Transitionals can't read \(sourceName) yet. It needs the model the Mac test picks.")
            return
        }
        do {
            lines = try await PagePipeline.read(image, languages: readerLanguages, sourceID: sourceID)
        } catch {
            stage = .failed("Reading failed: \(error.localizedDescription)")
            return
        }
        if lines.isEmpty {
            stage = .done
            note = "No text found. Try closer, straighter or in better light."
            return
        }
        guard StandIns.canTranslate(sourceID) else {
            stage = .done
            note = "Read, but there's no translator for \(sourceName) on the phone yet. Tap a line to see the original."
            return
        }
        stage = .translating
        configuration = TranslationSession.Configuration(source: StandIns.translationLanguage(for: sourceID),
                                                         target: Locale.Language(identifier: target))
    }

    /// Called from `.translationTask`, which owns the session. Lines fill in one
    /// at a time, so a line in another language can't sink the rest.
    func translate(with session: TranslationSession) async {
        var failed = 0
        for i in lines.indices {
            if Task.isCancelled { return }
            var line = lines[i]
            if !(await PagePipeline.translate(&line, with: session)) { failed += 1 }
            lines[i] = line
        }
        configuration = nil
        if failed == lines.count {
            stage = .failed("Translating failed. If the text is already in \(StandIns.displayName(target)), there's nothing to translate.")
            return
        }
        painted = Painter.paint(photo, lines: lines)
        stage = .done
        if failed > 0 { note = "\(failed) of \(lines.count) lines couldn't be translated. Tap them to see the original." }
    }
}

/// The careful photo path, shared by single photos and document pages.
enum PagePipeline {
    /// Reads, groups into sentences and finds each sentence's colours.
    static func read(_ image: CGImage, languages: [String], sourceID: String?) async throws -> [PaintedLine] {
        let reader = VisionReader(languages: languages, correctWords: StandIns.correctsWords(for: sourceID), smallestText: 1.0 / 120)
        let read = try await reader.readPhoto(image)
        let pixels = RGBAImage(image)
        return Engine.group(read).enumerated().map { index, block in
            let colours = pixels.map { Engine.colours(of: $0, in: block.rect) } ?? (paper: UIColor.white, ink: UIColor.black)
            return PaintedLine(id: index, block: block, paper: colours.paper, ink: colours.ink)
        }
    }

    /// Translates one line in place. False if it couldn't be translated.
    static func translate(_ line: inout PaintedLine, with session: TranslationSession) async -> Bool {
        do {
            let response = try await session.translate(line.block.text)
            line.translation = response.targetText
            line.detectedLanguage = response.sourceLanguage.minimalIdentifier
            line.warnings = Engine.check(source: line.block.text, translation: response.targetText)
            return true
        } catch {
            return false
        }
    }
}
