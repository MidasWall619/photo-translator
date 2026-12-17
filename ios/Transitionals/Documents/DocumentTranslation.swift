import SwiftUI
import Translation

/// Reads, translates and paints each new page, one after another, and keeps
/// the document's folder and PDFs up to date.
@MainActor
final class DocumentTranslation: ObservableObject {
    @Published private(set) var document: TranslatedDocument
    @Published private(set) var progress: String?
    @Published private(set) var problem: String?
    @Published var configuration: TranslationSession.Configuration?

    /// Pages read but not yet translated, by page number.
    private var waiting: [Int: [PaintedLine]] = [:]

    init(document: TranslatedDocument) {
        self.document = document
    }

    var busy: Bool { progress != nil }

    func rename(to name: String) {
        if let renamed = DocumentStore.rename(document, to: name) { document = renamed }
    }

    /// Picks up pages left untranslated last time, for example if the app was closed while translating.
    func resume() async {
        guard waiting.isEmpty, !busy, StandIns.canTranslate(document.sourceID),
              let languages = StandIns.readerLanguages(for: document.sourceID) else { return }
        let left = document.pages.filter { !$0.translated && !$0.lines.isEmpty }
        for page in left {
            progress = "Reading page \(page.number) again…"
            guard let image = UIImage(contentsOfFile: document.original(page.number).path)?.upright(), let cg = image.cgImage,
                  let lines = try? await PagePipeline.read(cg, languages: languages, sourceID: document.sourceID), !lines.isEmpty
            else { continue }
            waiting[page.number] = lines
        }
        progress = nil
        if !waiting.isEmpty, configuration == nil {
            configuration = TranslationSession.Configuration(source: StandIns.translationLanguage(for: document.sourceID),
                                                             target: Locale.Language(identifier: document.target))
        }
    }

    /// Adds scanned pages to the end of the document.
    func add(_ scans: [UIImage]) async {
        guard !scans.isEmpty else { return }
        guard let languages = StandIns.readerLanguages(for: document.sourceID) else {
            problem = "Transitionals can't read \(document.sourceName) yet, so the pages are saved without translations."
            for scan in scans { savePage(scan.upright(), lines: []) }
            DocumentStore.save(document)
            return
        }
        for (i, scan) in scans.enumerated() {
            progress = "Reading page \(i + 1) of \(scans.count)…"
            let image = scan.upright()
            var lines: [PaintedLine] = []
            if let cg = image.cgImage {
                lines = (try? await PagePipeline.read(cg, languages: languages, sourceID: document.sourceID)) ?? []
            }
            let number = savePage(image, lines: lines)
            if !lines.isEmpty { waiting[number] = lines }
        }
        DocumentStore.save(document)
        progress = nil
        if waiting.isEmpty { return }
        if StandIns.canTranslate(document.sourceID) {
            if configuration == nil {
                configuration = TranslationSession.Configuration(source: StandIns.translationLanguage(for: document.sourceID),
                                                                 target: Locale.Language(identifier: document.target))
            }
        } else {
            problem = "There's no translator for \(document.sourceName) on the phone yet. The pages and their text are saved."
            waiting.removeAll()
        }
    }

    @discardableResult
    private func savePage(_ image: UIImage, lines: [PaintedLine]) -> Int {
        let number = (document.pages.map(\.number).max() ?? 0) + 1
        DocumentStore.write(image, to: document.original(number))
        document.pages.append(DocumentPage(number: number, lines: lines.map { PageLine(original: $0.block.text) }, translated: false))
        return number
    }

    /// Called from `.translationTask`, which owns the session.
    func translate(with session: TranslationSession) async {
        while let number = waiting.keys.min(), var lines = waiting[number] {
            if Task.isCancelled { return }
            let total = document.pages.count
            progress = "Translating page \(number) of \(total)…"
            for i in lines.indices {
                if Task.isCancelled { return }
                var line = lines[i]
                _ = await PagePipeline.translate(&line, with: session)
                lines[i] = line
            }
            waiting[number] = nil
            if let original = UIImage(contentsOfFile: document.original(number).path) {
                DocumentStore.write(Painter.paint(original.upright(), lines: lines), to: document.translated(number))
            }
            if let p = document.pages.firstIndex(where: { $0.number == number }) {
                document.pages[p].lines = lines.map { PageLine(original: $0.block.text, translation: $0.translation) }
                document.pages[p].translated = true
            }
            DocumentStore.saveInfo(document)
        }
        progress = "Making the PDFs…"
        DocumentStore.save(document)
        progress = nil
        configuration = nil
    }
}
