import Photos
import UIKit

/// A recorded video and everything that was translated in it.
struct Recording: Codable, Identifiable, Hashable {
    let id: String
    let date: Date
    let duration: Double
    let source: String
    let target: String
    let entries: [TranscriptEntry]

    var video: URL { RecordingStore.videoURL(id) }
    var transcript: URL { RecordingStore.folder.appending(path: "\(id).txt") }
    var subtitles: URL { RecordingStore.folder.appending(path: "\(id).srt") }
}

/// Recordings live in the app's Documents folder, which the Files app shows,
/// as a video, a readable transcript, subtitles and a little JSON.
enum RecordingStore {
    static var folder: URL {
        let url = URL.documentsDirectory.appending(path: "Recordings", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func newID() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Transitionals \(f.string(from: Date()))"
    }

    static func videoURL(_ id: String) -> URL { folder.appending(path: "\(id).mov") }
    private static func infoURL(_ id: String) -> URL { folder.appending(path: "\(id).json") }

    static func save(_ recording: Recording, text: String, subtitles: String) {
        let heading = "\(recording.id)\nFrom \(recording.source) into \(recording.target)\n\n"
        try? (heading + text).write(to: recording.transcript, atomically: true, encoding: .utf8)
        try? subtitles.write(to: recording.subtitles, atomically: true, encoding: .utf8)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(recording).write(to: infoURL(recording.id), options: .atomic)
    }

    static func all() -> [Recording] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Recording.self, from: Data(contentsOf: $0)) }
            .filter { FileManager.default.fileExists(atPath: $0.video.path) }
            .sorted { $0.date > $1.date }
    }

    static func delete(_ recording: Recording) {
        for url in [recording.video, recording.transcript, recording.subtitles, infoURL(recording.id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// Saving to the photo library. Asks only to add, never to read.
enum Library {
    static func save(image: UIImage) async -> Bool {
        await save { PHAssetChangeRequest.creationRequestForAsset(from: image) }
    }

    static func save(videoAt url: URL) async -> Bool {
        await save { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
    }

    private static func save(_ change: @escaping () -> Void) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges(change)
            return true
        } catch {
            return false
        }
    }
}
