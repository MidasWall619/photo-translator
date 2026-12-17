import AVFoundation
import SwiftUI

/// Point the camera and read the translation as you look. Take a picture or
/// record a video with the translations painted on.
struct LiveView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @AppStorage("sourceLanguage") private var source = ""    // empty: detect
    @StateObject private var model = LiveTranslation()
    @State private var photo: PickedPhoto?
    @State private var finished: Recording?
    @State private var busy = false
    @State private var flash = false

    var body: some View {
        NavigationStack {
            ZStack {
                CameraDisplay(layer: model.camera.displayLayer)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                Color.white.opacity(flash ? 0.6 : 0).ignoresSafeArea().allowsHitTesting(false)
                VStack(spacing: 12) {
                    topBar
                    if let problem = model.problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .padding(10)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    Spacer()
                    ticker
                    controls
                }
                .padding()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $photo) { photo in
                ResultView(photo: photo.image, sourceID: model.sourceID, target: target, saveWhenDone: true)
            }
            .sheet(item: $finished) { recording in
                NavigationStack { RecordingDetailView(recording: recording) }
            }
            .task { await model.start(sourceID: source.isEmpty ? nil : source, target: target) }
            .onDisappear { model.stop() }
            .onChange(of: source) { _, new in model.setLanguages(sourceID: new.isEmpty ? nil : new, target: target) }
            .onChange(of: target) { _, new in model.setLanguages(sourceID: source.isEmpty ? nil : source, target: new) }
            .translationTask(model.configuration) { session in await model.serve(session) }
        }
    }

    private var topBar: some View {
        HStack {
            Menu {
                Picker("Written in", selection: $source) {
                    Text("Detect the language").tag("")
                    ForEach(Engine.languages) { Text($0.name).tag($0.id) }
                }
            } label: {
                Label("\(model.sourceName) → \(StandIns.displayName(target))", systemImage: "globe")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            Spacer()
            if let since = model.recordingSince {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Label(Duration.seconds(context.date.timeIntervalSince(since)).formatted(.time(pattern: .minuteSecond)), systemImage: "record.circle")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.red, in: Capsule())
                }
                .accessibilityLabel("Recording")
            }
        }
    }

    /// The latest lines as text, for reading along and for VoiceOver.
    private var ticker: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.lines.suffix(3)) { line in
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.translation ?? "…").font(.callout.weight(.semibold))
                    Text(line.original).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(model.lines.isEmpty ? 0 : 12)
        .background(model.lines.isEmpty ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.ultraThinMaterial), in: RoundedRectangle(cornerRadius: 14))
        .animation(.easeOut(duration: 0.2), value: model.lines)
    }

    private var controls: some View {
        HStack {
            NavigationLink { RecordingsView() } label: {
                Image(systemName: "film.stack").font(.title2).frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Recordings")
            Spacer()
            Button { Task { await takePhoto() } } label: {
                Circle().fill(.white).frame(width: 72, height: 72)
                    .overlay(Circle().stroke(.black.opacity(0.2), lineWidth: 3).padding(4))
            }
            .disabled(busy || model.isRecording)
            .accessibilityLabel("Take a picture")
            Spacer()
            Button { Task { await toggleRecording() } } label: {
                RoundedRectangle(cornerRadius: model.isRecording ? 6 : 28)
                    .fill(.red)
                    .frame(width: model.isRecording ? 28 : 44, height: model.isRecording ? 28 : 44)
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
                    .animation(.snappy, value: model.isRecording)
            }
            .disabled(busy)
            .accessibilityLabel(model.isRecording ? "Stop recording" : "Record video")
        }
        .sensoryFeedback(.impact, trigger: model.isRecording)
    }

    private func takePhoto() async {
        busy = true
        withAnimation(.easeOut(duration: 0.15)) { flash = true }
        let image = await model.takePhoto()
        withAnimation(.easeIn(duration: 0.25)) { flash = false }
        busy = false
        if let image { photo = PickedPhoto(image: image) }
    }

    private func toggleRecording() async {
        busy = true
        defer { busy = false }
        if model.isRecording {
            finished = await model.stopRecording()
        } else {
            await model.startRecording()
        }
    }
}

/// Shows the camera frames, with the translations already painted in.
struct CameraDisplay: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    final class Host: UIView {
        var shown: CALayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            shown?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.backgroundColor = .black
        view.layer.addSublayer(layer)
        view.shown = layer
        return view
    }

    func updateUIView(_ view: Host, context: Context) {}
}
