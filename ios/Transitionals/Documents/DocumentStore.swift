import ImageIO
import UIKit

struct PageLine: Codable, Hashable {
    let original: String
    var translation: String?
}

struct DocumentPage: Codable, Hashable, Identifiable {
    let number: Int
    var lines: [PageLine]
    var translated: Bool
    var id: Int { number }
}

/// Pages photographed in a row, kept together in one folder:
///
///     Translated Documents/<name>/
///         Original/Page 01.jpg …
///         Translated/Page 01.jpg …
///         <name> (original).pdf
///         <name> (translated).pdf
///         <name> (text).txt
///         document.json
struct TranslatedDocument: Codable, Hashable, Identifiable {
    var name: String
    let created: Date
    let sourceID: String?
    let target: String
    var pages: [DocumentPage] = []

    var id: String { name }
    var folder: URL { DocumentStore.root.appending(path: name, directoryHint: .isDirectory) }
    var originalPDF: URL { folder.appending(path: "\(name) (original).pdf") }
    var translatedPDF: URL { folder.appending(path: "\(name) (translated).pdf") }
    var textFile: URL { folder.appending(path: "\(name) (text).txt") }

    func original(_ number: Int) -> URL { folder.appending(path: "Original/\(Self.file(number))") }
    func translated(_ number: Int) -> URL { folder.appending(path: "Translated/\(Self.file(number))") }
    /// The translated page if there is one, otherwise the original.
    func best(_ number: Int) -> URL {
        let t = translated(number)
        return FileManager.default.fileExists(atPath: t.path) ? t : original(number)
    }

    private static func file(_ number: Int) -> String { String(format: "Page %02d.jpg", number) }

    var sourceName: String {
        guard let sourceID else { return "Detect" }
        return Engine.languages.first { $0.id == sourceID }?.name ?? sourceID
    }
}

/// Documents live in the app's Documents folder, which the Files app shows.
enum DocumentStore {
    static var root: URL {
        let url = URL.documentsDirectory.appending(path: "Translated Documents", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func create(sourceID: String?, target: String) -> TranslatedDocument {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm"
        var name = "Document \(f.string(from: Date()))"
        var n = 2
        while FileManager.default.fileExists(atPath: root.appending(path: name).path) {
            name = "Document \(f.string(from: Date())) (\(n))"
            n += 1
        }
        let document = TranslatedDocument(name: name, created: Date(), sourceID: sourceID, target: target)
        for sub in ["Original", "Translated"] {
            try? FileManager.default.createDirectory(at: document.folder.appending(path: sub), withIntermediateDirectories: true)
        }
        saveInfo(document)
        return document
    }

    static func write(_ image: UIImage, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? image.jpegData(compressionQuality: 0.85)?.write(to: url, options: .atomic)
    }

    static func saveInfo(_ document: TranslatedDocument) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(document).write(to: document.folder.appending(path: "document.json"), options: .atomic)
    }

    /// Writes the JSON, the text file and both PDFs.
    static func save(_ document: TranslatedDocument) {
        saveInfo(document)
        var text = "\(document.name)\nFrom \(document.sourceName) into \(StandIns.displayName(document.target))\n"
        for page in document.pages {
            text += "\n— Page \(page.number) —\n\n"
            for line in page.lines {
                text += line.original + "\n"
                if let translation = line.translation, translation != line.original { text += "    " + translation + "\n" }
            }
        }
        try? text.write(to: document.textFile, atomically: true, encoding: .utf8)
        makePDF(document.pages.map { document.original($0.number) }, at: document.originalPDF)
        makePDF(document.pages.map { document.best($0.number) }, at: document.translatedPDF)
    }

    /// One PDF page per picture, US Letter wide, as tall as the picture needs.
    static func makePDF(_ images: [URL], at url: URL) {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        try? renderer.writePDF(to: url) { context in
            for file in images {
                guard let image = UIImage(contentsOfFile: file.path), image.size.width > 0 else { continue }
                let page = CGRect(x: 0, y: 0, width: 612, height: 612 * image.size.height / image.size.width)
                context.beginPage(withBounds: page, pageInfo: [:])
                image.draw(in: page)
            }
        }
    }

    static func all() -> [TranslatedDocument] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { try? decoder.decode(TranslatedDocument.self, from: Data(contentsOf: $0.appending(path: "document.json"))) }
            .sorted { $0.created > $1.created }
    }

    static func delete(_ document: TranslatedDocument) {
        try? FileManager.default.removeItem(at: document.folder)
    }

    /// Renames the folder and its files. Returns the renamed document, or nil if the name is taken.
    static func rename(_ document: TranslatedDocument, to newName: String) -> TranslatedDocument? {
        let clean = newName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != document.name else { return nil }
        var renamed = document
        renamed.name = clean
        guard !FileManager.default.fileExists(atPath: renamed.folder.path),
              (try? FileManager.default.moveItem(at: document.folder, to: renamed.folder)) != nil else { return nil }
        for old in [document.originalPDF, document.translatedPDF, document.textFile] {
            try? FileManager.default.removeItem(at: renamed.folder.appending(path: old.lastPathComponent))
        }
        save(renamed)
        return renamed
    }
}

enum Thumbnail {
    /// A small copy of a picture on disk, without loading the whole thing.
    static func load(_ url: URL, maxPixels: CGFloat) -> UIImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}
