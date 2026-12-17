import SwiftUI
import Translation

/// The live camera's brain: turns reads into translations, keeps the overlay
/// up to date, and writes the transcript while recording.
@MainActor
final class LiveTranslation: ObservableObject {
    struct LiveLine: Identifiable, Hashable {
        let id: Int
        let original: String
        let translation: String?
    }

    @Published var configuration: TranslationSession.Configuration?
    @Published private(set) var lines: [LiveLine] = []
    @Published private(set) var recordingSince: Date?
    @Published private(set) var problem: String?

    let camera = LiveCamera()

    private(set) var sourceID: String?
    private var target = "en"
    private var translations: [String: String] = [:]
    private var warnings: [String: Warnings] = [:]
    private var asked: Set<String> = []
    private var requests: AsyncStream<[String]>.Continuation?
    private var tracks: [LiveTrack] = []
    private var colours: [Int: (paper: UIColor, ink: UIColor)] = [:]
    private var latest: Double = 0

    private var transcript: TranscriptBuilder?
    private var recordingID: String?
    private var recordStart: Double?    // the camera clock, set by the first recorded frame

    var isRecording: Bool { recordingSince != nil }

    var sourceName: String {
        guard let sourceID else { return "Detect" }
        return Engine.languages.first { $0.id == sourceID }?.name ?? sourceID
    }

    func start(sourceID: String?, target: String) async {
        camera.onRead = { [weak self] read in
            Task { @MainActor in self?.handle(read) }
        }
        setLanguages(sourceID: sourceID, target: target)
        do {
            try await camera.start()
        } catch {
            problem = error.localizedDescription
        }
    }

    func stop() {
        if isRecording { Task { _ = await stopRecording() } }
        camera.stop()
    }

    func setLanguages(sourceID: String?, target: String) {
        self.sourceID = sourceID
        self.target = target
        translations = [:]
        warnings = [:]
        asked = []
        problem = nil
        guard let readerLanguages = StandIns.readerLanguages(for: sourceID) else {
            problem = "Transitionals can't read \(sourceName) yet. It needs the model the Mac test picks."
            configuration = nil
            refresh()
            return
        }
        camera.setReader(languages: readerLanguages, correctWords: StandIns.correctsWords(for: sourceID))
        if StandIns.canTranslate(sourceID) {
            configuration = TranslationSession.Configuration(source: StandIns.translationLanguage(for: sourceID),
                                                             target: Locale.Language(identifier: target))
        } else {
            configuration = nil
            problem = "Reading only: there's no translator for \(sourceName) on the phone yet."
        }
        refresh()
    }

    // MARK: Reads and translations

    private func handle(_ read: LiveCamera.Read) {
        guard StandIns.readerLanguages(for: sourceID) != nil else { return }
        tracks = read.tracks
        latest = read.time
        for (id, c) in read.colours { colours[id] = c }
        let alive = Set(tracks.map(\.id))
        colours = colours.filter { alive.contains($0.key) }

        let wanted = Set(tracks.filter(\.stable).map(\.text)).filter { translations[$0] == nil && !asked.contains($0) }
        if !wanted.isEmpty, configuration != nil {
            asked.formUnion(wanted)
            requests?.yield(Array(wanted))
        }
        noteTranscript()
        refresh()
    }

    /// Called from `.translationTask`, which owns the session. Runs until the languages change.
    func serve(_ session: TranslationSession) async {
        let (stream, continuation) = AsyncStream.makeStream(of: [String].self)
        requests = continuation
        let waiting = asked.filter { translations[$0] == nil }
        if !waiting.isEmpty { continuation.yield(Array(waiting)) }
        for await texts in stream {
            for text in texts where translations[text] == nil {
                // One at a time, so a line in another language can't sink the rest.
                do {
                    let response = try await session.translate(text)
                    translations[text] = response.targetText
                    warnings[text] = Engine.check(source: text, translation: response.targetText)
                } catch {
                    if Task.isCancelled { asked.remove(text); break }
                    // Left in `asked`, so it isn't tried again on every frame.
                }
            }
            noteTranscript()
            refresh()
        }
        requests = nil
    }

    private func refresh() {
        // Only what the camera saw in the last half second, so nothing hangs in the air after a pan.
        let shown = tracks.filter { $0.stable && latest - $0.lastSeen < 0.5 }
        camera.setOverlay(shown.compactMap { track in
            guard let translation = translations[track.text], translation != track.text else { return nil }
            let c = colours[track.id] ?? (paper: .white, ink: .black)
            return OverlayItem(rect: track.rect, text: translation, paper: c.paper, ink: c.ink,
                               warn: warnings[track.text]?.any == true, unsure: track.confidence < 0.5)
        })
        lines = shown.sorted { $0.rect.minY < $1.rect.minY }
            .map { LiveLine(id: $0.id, original: $0.text, translation: translations[$0.text]) }
    }

    private func noteTranscript() {
        guard let transcript, let start = recordStart else { return }
        for track in tracks where track.stable && track.lastSeen >= start {
            transcript.note(track: track.id, start: max(track.firstSeen, start) - start, end: track.lastSeen - start,
                            original: track.text, translation: translations[track.text])
        }
    }

    // MARK: Pictures and recording

    func takePhoto() async -> UIImage? {
        await withCheckedContinuation { done in camera.takePhoto { done.resume(returning: $0) } }
    }

    func startRecording() async {
        guard !isRecording else { return }
        let id = RecordingStore.newID()
        recordingID = id
        transcript = TranscriptBuilder()
        recordStart = nil
        recordingSince = Date()
        await camera.startRecording(to: RecordingStore.videoURL(id)) { [weak self] time in
            Task { @MainActor in self?.recordStart = time }
        }
    }

    /// Finishes the video, saves it and its transcript, and copies the video to Photos.
    func stopRecording() async -> Recording? {
        guard let since = recordingSince else { return nil }
        recordingSince = nil
        noteTranscript()
        let url: URL? = await withCheckedContinuation { done in camera.stopRecording { done.resume(returning: $0) } }
        defer { transcript = nil; recordingID = nil; recordStart = nil }
        guard let url, let id = recordingID, let transcript else {
            problem = "The recording couldn't be saved."
            return nil
        }
        let recording = Recording(id: id, date: since, duration: Date().timeIntervalSince(since),
                                  source: sourceName, target: StandIns.displayName(target), entries: transcript.entries)
        RecordingStore.save(recording, text: transcript.text, subtitles: transcript.subtitles)
        if !(await Library.save(videoAt: url)) { problem = "Saved in Recordings, but not to Photos. Allow it in Settings → Privacy → Photos." }
        return recording
    }
}
