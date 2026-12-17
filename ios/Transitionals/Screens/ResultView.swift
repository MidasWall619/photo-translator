import SwiftUI
import Translation

/// The painted photo. Outlines appear as soon as text is found, then the
/// translations fill in. Tap a line for its details.
struct ResultView: View {
    @StateObject private var model: PhotoTranslation
    @State private var showOriginal = false
    @State private var selected: PaintedLine?
    @State private var zoom: CGFloat = 1
    @State private var settledZoom: CGFloat = 1
    @State private var saved = false

    init(photo: UIImage, sourceID: String?, target: String) {
        _model = StateObject(wrappedValue: PhotoTranslation(photo: photo, sourceID: sourceID, target: target))
    }

    private var shown: UIImage { showOriginal ? model.photo : (model.painted ?? model.photo) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let size = model.photo.size
                let scale = min(geo.size.width / size.width, geo.size.height / size.height)
                let origin = CGPoint(x: (geo.size.width - size.width * scale) / 2, y: (geo.size.height - size.height * scale) / 2)
                ZStack(alignment: .topLeading) {
                    Image(uiImage: shown)
                        .resizable()
                        .frame(width: size.width * scale, height: size.height * scale)
                        .offset(x: origin.x, y: origin.y)
                        .accessibilityHidden(true)
                    ForEach(model.lines) { line in
                        outline(line, scale: scale, origin: origin)
                    }
                }
                .scaleEffect(zoom)
                .gesture(MagnifyGesture()
                    .onChanged { zoom = max(1, min(6, settledZoom * $0.magnification)) }
                    .onEnded { _ in settledZoom = zoom })
                .onTapGesture(count: 2) { withAnimation { zoom = 1; settledZoom = 1 } }
            }
            .clipped()
            footer
        }
        .navigationTitle(model.sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if model.painted != nil {
                    Button(saved ? "Saved" : "Save", systemImage: saved ? "checkmark" : "square.and.arrow.down") {
                        UIImageWriteToSavedPhotosAlbum(shown, nil, nil, nil)
                        saved = true
                    }
                    ShareLink(item: Image(uiImage: shown), preview: SharePreview("Translated photo", image: Image(uiImage: shown)))
                }
            }
        }
        .task { await model.start() }
        .translationTask(model.configuration) { session in
            await model.translate(with: session)
        }
        .sheet(item: $selected) { line in
            LineDetailView(line: line, sourceName: model.sourceName).presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func outline(_ line: PaintedLine, scale: CGFloat, origin: CGPoint) -> some View {
        let r = line.block.rect
        let pending = line.translation == nil
        let warn = line.lowConfidence || line.warnings?.any == true
        let visible = pending || showOriginal || warn
        RoundedRectangle(cornerRadius: 3)    // stays tappable when the outline is hidden
            .stroke((warn ? Color.orange : Color.accentColor).opacity(visible ? 1 : 0),
                    style: StrokeStyle(lineWidth: 2, dash: line.lowConfidence ? [6, 4] : []))
            .contentShape(Rectangle())
            .frame(width: r.width * scale + 4, height: r.height * scale + 4)
            .offset(x: origin.x + r.minX * scale - 2, y: origin.y + r.minY * scale - 2)
            .onTapGesture { selected = line }
            .accessibilityElement()
            .accessibilityLabel(line.translation ?? line.block.text)
            .accessibilityHint(line.translation == nil ? "Not translated" : "Original: \(line.block.text)")
            .accessibilityAddTraits(.isButton)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            switch model.stage {
            case .reading:
                ProgressView("Reading…")
            case .translating:
                ProgressView("Translating \(model.lines.count) \(model.lines.count == 1 ? "line" : "lines")…")
            case .done:
                if let note = model.note { Text(note).font(.callout) }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
            }
            if model.painted != nil {
                Picker("Show", selection: $showOriginal) {
                    Text("Translated").tag(false)
                    Text("Original").tag(true)
                }
                .pickerStyle(.segmented)
            }
            Text("Don't rely on this alone for allergies or medicine.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
