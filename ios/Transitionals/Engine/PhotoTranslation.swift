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
            let read = try await VisionReader().read(image, languages: readerLanguages, correctWords: StandIns.correctsWords(for: sourceID))
            let pixels = RGBAImage(image)
            lines = Engine.group(read).enumerated().map { index, block in
                let colours = pixels.map { Engine.colours(of: $0, in: block.rect) } ?? (paper: UIColor.white, ink: UIColor.black)
                return PaintedLine(id: index, block: block, paper: colours.paper, ink: colours.ink)
            }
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

    /// Called from `.translationTask`, which owns the session.
    func translate(with session: TranslationSession) async {
        let requests = lines.map { TranslationSession.Request(sourceText: $0.block.text, clientIdentifier: String($0.id)) }
        do {
            let responses = try await session.translations(from: requests)
            for response in responses {
                guard let id = response.clientIdentifier.flatMap(Int.init), let i = lines.firstIndex(where: { $0.id == id }) else { continue }
                lines[i].translation = response.targetText
                lines[i].detectedLanguage = response.sourceLanguage.minimalIdentifier
                lines[i].warnings = Engine.check(source: lines[i].block.text, translation: response.targetText)
            }
            painted = Painter.paint(photo, lines: lines)
            stage = .done
        } catch {
            stage = .failed("Translating failed: \(error.localizedDescription)")
        }
        configuration = nil
    }
}
