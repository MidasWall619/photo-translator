@preconcurrency import AVFoundation
import UIKit

/// The live camera: reads text a few times a second, paints the latest
/// translations into every frame, shows those frames, and records them.
///
/// Frames, painting and recording happen on `videoQueue`; reading happens on
/// `readQueue`, on a copy of the frame taken before anything was painted.
final class LiveCamera: NSObject, @unchecked Sendable {
    enum Failure: LocalizedError {
        case noCamera, notAllowed
        var errorDescription: String? {
            switch self {
            case .noCamera: "This device has no camera."
            case .notAllowed: "Transitionals isn't allowed to use the camera. Turn it on in Settings → Privacy → Camera."
            }
        }
    }

    /// One read: the tracks, the paper and ink of each, and the frame's time and size.
    struct Read {
        var tracks: [LiveTrack]
        var colours: [Int: (paper: UIColor, ink: UIColor)]
        var time: Double
        var frameSize: CGSize
    }

    let displayLayer = AVSampleBufferDisplayLayer()
    /// Called on a background queue after each read.
    var onRead: (@Sendable (Read) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "transitionals.session")
    private let videoQueue = DispatchQueue(label: "transitionals.video", qos: .userInteractive)
    private let readQueue = DispatchQueue(label: "transitionals.read", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let stillOutput = AVCapturePhotoOutput()
    private var micInput: AVCaptureDeviceInput?
    private var configured = false

    private let compositor = OverlayCompositor()     // videoQueue
    private let tracker = Tracker()                  // readQueue
    private var reading = false                      // videoQueue
    private var lastRead = -Double.infinity          // videoQueue
    private var latestFrame: CVPixelBuffer?          // videoQueue, already painted

    private let lock = NSLock()
    private var overlay: [OverlayItem] = []          // lock
    private var reader = VisionReader(smallestText: 1.0 / 50)    // lock

    // Recording, all on videoQueue.
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var pendingURL: URL?
    private var onStarted: (@Sendable (Double) -> Void)?
    private var startTime: CMTime?
    private var photoDone: ((UIImage?) -> Void)?

    override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspectFill
    }

    // MARK: Session

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.notAllowed }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    if !self.configured { try self.configure() }
                    self.session.startRunning()
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        sessionQueue.async { self.session.stopRunning() }
    }

    /// The triple camera switches to its macro lens on its own, which matters for menus held close.
    private static func bestCamera() -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
                                         mediaType: .video, position: .back).devices.first
    }

    private func configure() throws {
        guard let camera = Self.bestCamera() else { throw Failure.noCamera }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080
        let input = try AVCaptureDeviceInput(device: camera)
        if session.canAddInput(input) { session.addInput(input) }

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        audioOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
        if session.canAddOutput(stillOutput) { session.addOutput(stillOutput) }

        for connection in [videoOutput.connection(with: .video), stillOutput.connection(with: .video)] {
            if let connection, connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }    // portrait
        }
        if let biggest = camera.activeFormat.supportedMaxPhotoDimensions.last { stillOutput.maxPhotoDimensions = biggest }
        stillOutput.maxPhotoQualityPrioritization = .quality

        try camera.lockForConfiguration()
        if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
        if camera.isSmoothAutoFocusSupported { camera.isSmoothAutoFocusEnabled = true }
        camera.unlockForConfiguration()
        configured = true
    }

    /// Which languages to read. Empty: detect.
    func setReader(languages: [String], correctWords: Bool) {
        lock.withLock {
            reader.languages = languages
            reader.correctWords = correctWords
        }
    }

    func setOverlay(_ items: [OverlayItem]) {
        lock.withLock { overlay = items }
    }

    // MARK: Pictures

    /// A full resolution photo, without the overlay. The caller reads it
    /// carefully, which is more accurate than the live view.
    func takePhoto(_ done: @escaping (UIImage?) -> Void) {
        videoQueue.async {
            self.photoDone = done
            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.stillOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            self.stillOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    /// The frame on screen right now, with the translations painted on.
    func snapshot(_ done: @escaping (UIImage?) -> Void) {
        videoQueue.async {
            let image = self.latestFrame?.snapshot().map { UIImage(cgImage: $0) }
            DispatchQueue.main.async { done(image) }
        }
    }

    // MARK: Recording

    /// `started` gets the time of the first recorded frame, on the clock the reads use.
    func startRecording(to url: URL, started: @escaping @Sendable (Double) -> Void) async {
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            sessionQueue.async {
                if mic, self.micInput == nil, let device = AVCaptureDevice.default(for: .audio),
                   let input = try? AVCaptureDeviceInput(device: device) {
                    self.session.beginConfiguration()
                    if self.session.canAddInput(input) { self.session.addInput(input); self.micInput = input }
                    self.session.commitConfiguration()
                }
                done.resume()
            }
        }
        videoQueue.async {
            self.pendingURL = url
            self.onStarted = started
        }
    }

    /// Finishes the file. `done` gets its address, or nil if nothing was recorded.
    func stopRecording(_ done: @escaping @Sendable (URL?) -> Void) {
        videoQueue.async {
            self.pendingURL = nil
            guard let writer = self.writer, writer.status == .writing else {
                self.resetWriter()
                done(nil)
                return
            }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            let url = writer.outputURL
            writer.finishWriting {
                done(writer.status == .completed ? url : nil)
            }
            self.resetWriter()
            self.sessionQueue.async {
                if let mic = self.micInput {
                    self.session.beginConfiguration()
                    self.session.removeInput(mic)
                    self.session.commitConfiguration()
                    self.micInput = nil
                }
            }
        }
    }

    private func resetWriter() {
        writer = nil
        videoInput = nil
        audioInput = nil
        adaptor = nil
        startTime = nil
    }

    private func beginWriting(to url: URL, width: Int, height: Int, at time: CMTime) {
        do {
            try? FileManager.default.removeItem(at: url)
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
            video.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
            if writer.canAdd(video) { writer.add(video) }
            var audio: AVAssetWriterInput?
            if micInput != nil, let settings = audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) {
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
                input.expectsMediaDataInRealTime = true
                if writer.canAdd(input) { writer.add(input); audio = input }
            }
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: time)
            self.writer = writer
            videoInput = video
            audioInput = audio
            self.adaptor = adaptor
            startTime = time
            onStarted?(time.seconds)
        } catch {
            resetWriter()
        }
    }
}

extension LiveCamera: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if output === audioOutput {
            if let start = startTime, time >= start, let audioInput, audioInput.isReadyForMoreMediaData { audioInput.append(sampleBuffer) }
            return
        }
        guard let frame = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Read a clean copy, at most about three times a second.
        if !reading, time.seconds - lastRead > 0.3, let copy = frame.snapshot() {
            reading = true
            lastRead = time.seconds
            let reader = lock.withLock { self.reader }
            readQueue.async { self.read(copy, with: reader, at: time.seconds) }
        }

        compositor.draw(lock.withLock { overlay }, on: frame)
        latestFrame = frame

        if let url = pendingURL, writer == nil {
            beginWriting(to: url, width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame), at: time)
        }
        if let adaptor, let videoInput, videoInput.isReadyForMoreMediaData {
            adaptor.append(frame, withPresentationTime: time)
        }

        show(sampleBuffer)
    }

    private func show(_ sampleBuffer: CMSampleBuffer) {
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sampleBuffer)
    }

    private func read(_ image: CGImage, with reader: VisionReader, at time: Double) {
        let lines = (try? reader.recognize(image)) ?? []
        let tracks = tracker.update(lines, time: time)
        var colours: [Int: (paper: UIColor, ink: UIColor)] = [:]
        if tracks.contains(where: \.stable), let pixels = RGBAImage(image) {
            for track in tracks where track.stable { colours[track.id] = Engine.colours(of: pixels, in: track.rect) }
        }
        onRead?(Read(tracks: tracks, colours: colours, time: time, frameSize: CGSize(width: image.width, height: image.height)))
        videoQueue.async { self.reading = false }
    }
}

extension LiveCamera: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        videoQueue.async {
            let done = self.photoDone
            self.photoDone = nil
            DispatchQueue.main.async { done?(image) }
        }
    }
}
