import SwiftUI
import VisionKit

/// Document mode: photograph pages one after another. Each document is a
/// folder of original and translated pages, with a PDF of each.
struct DocumentsView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @AppStorage("sourceLanguage") private var source = ""    // empty: detect
    @State private var documents: [TranslatedDocument] = []
    @State private var scanning = false
    @State private var opened: NewDocument?

    struct NewDocument: Identifiable, Hashable {
        let document: TranslatedDocument
        let scans: [UIImage]
        var id: String { document.id }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(documents) { document in
                    NavigationLink(value: document) { DocumentRow(document: document) }
                }
                .onDelete { offsets in
                    for i in offsets { DocumentStore.delete(documents[i]) }
                    documents.remove(atOffsets: offsets)
                }
            }
            .overlay {
                if documents.isEmpty {
                    ContentUnavailableView {
                        Label("No documents yet", systemImage: "doc.viewfinder")
                    } description: {
                        Text("Photograph pages one after another. Each document keeps the original and translated pages together, with a PDF of each.")
                    } actions: {
                        Button("Scan pages") { scanning = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Documents")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Written in", selection: $source) {
                            Text("Detect the language").tag("")
                            ForEach(Engine.languages) { Text($0.name).tag($0.id) }
                        }
                    } label: {
                        Label(source.isEmpty ? "Detect" : (Engine.languages.first { $0.id == source }?.name ?? source), systemImage: "globe")
                            .labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Scan pages", systemImage: "doc.viewfinder") { scanning = true }
                        .disabled(!VNDocumentCameraViewController.isSupported)
                }
            }
            .navigationDestination(for: TranslatedDocument.self) { DocumentDetailView(document: $0) }
            .navigationDestination(item: $opened) { DocumentDetailView(document: $0.document, scans: $0.scans) }
            .fullScreenCover(isPresented: $scanning) {
                DocumentScanner { scans in
                    guard !scans.isEmpty else { return }
                    opened = NewDocument(document: DocumentStore.create(sourceID: source.isEmpty ? nil : source, target: target), scans: scans)
                }
                .ignoresSafeArea()
            }
            .onAppear { documents = DocumentStore.all() }
        }
    }
}

private struct DocumentRow: View {
    let document: TranslatedDocument
    @State private var thumbnail: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFill() } else { Color.secondary.opacity(0.15) }
            }
            .frame(width: 44, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(document.name).font(.headline).lineLimit(1)
                Text("\(document.pages.count) \(document.pages.count == 1 ? "page" : "pages") · \(document.sourceName) → \(StandIns.displayName(document.target))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: document) {
            if let first = document.pages.first { thumbnail = Thumbnail.load(document.best(first.number), maxPixels: 160) }
        }
    }
}

/// One document: its pages, original or translated, and what to share.
struct DocumentDetailView: View {
    @StateObject private var model: DocumentTranslation
    @State private var pending: [UIImage]
    @State private var batch = 0
    @State private var showOriginal = false
    @State private var scanning = false
    @State private var viewing: DocumentPage?
    @State private var renaming = false
    @State private var newName = ""

    init(document: TranslatedDocument, scans: [UIImage] = []) {
        _model = StateObject(wrappedValue: DocumentTranslation(document: document))
        _pending = State(initialValue: scans)
    }

    private var document: TranslatedDocument { model.document }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let progress = model.progress {
                    ProgressView(progress).frame(maxWidth: .infinity).padding(.top, 8)
                }
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                }
                Picker("Show", selection: $showOriginal) {
                    Text("Translated").tag(false)
                    Text("Original").tag(true)
                }
                .pickerStyle(.segmented)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 16) {
                    ForEach(document.pages) { page in
                        Button { viewing = page } label: {
                            PageThumbnail(url: showOriginal ? document.original(page.number) : document.best(page.number),
                                          number: page.number, pending: !page.translated && !page.lines.isEmpty && !showOriginal)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Page \(page.number)")
                    }
                }
                Text("In the Files app: On My iPhone → Transitionals → Translated Documents → \(document.name)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle(document.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Add pages", systemImage: "plus.viewfinder") { scanning = true }
                    .disabled(model.busy)
                Menu {
                    ShareLink(item: document.translatedPDF) { Label("Translated PDF", systemImage: "doc.richtext") }
                    ShareLink(item: document.originalPDF) { Label("Original PDF", systemImage: "doc") }
                    ShareLink(item: document.textFile) { Label("Text", systemImage: "text.alignleft") }
                    ShareLink(items: document.pages.map { document.best($0.number) }) { Label("Translated pictures", systemImage: "photo.stack") }
                    ShareLink(items: document.pages.map { document.original($0.number) }) { Label("Original pictures", systemImage: "photo.stack") }
                    Divider()
                    Button("Rename", systemImage: "pencil") { newName = document.name; renaming = true }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .disabled(model.busy || document.pages.isEmpty)
            }
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.rename(to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { new in
                pending = new
                batch += 1
            }
            .ignoresSafeArea()
        }
        .sheet(item: $viewing) { page in
            PageViewer(url: showOriginal ? document.original(page.number) : document.best(page.number), page: page)
        }
        .task(id: batch) {
            let new = pending
            pending = []
            if new.isEmpty { await model.resume() } else { await model.add(new) }
        }
        .translationTask(model.configuration) { session in await model.translate(with: session) }
    }
}

private struct PageThumbnail: View {
    let url: URL
    let number: Int
    let pending: Bool
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image { Image(uiImage: image).resizable().scaledToFit() } else { Color.secondary.opacity(0.1).aspectRatio(0.75, contentMode: .fit) }
                if pending { ProgressView().padding(8).background(.ultraThinMaterial, in: Circle()) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
            Text("\(number)").font(.caption).foregroundStyle(.secondary)
        }
        .task(id: "\(url.path)\(pending)") { image = Thumbnail.load(url, maxPixels: 500) }
    }
}

/// One page, full size, with its text underneath.
private struct PageViewer: View {
    let url: URL
    let page: DocumentPage
    @State private var zoom: CGFloat = 1
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom)
                        .gesture(MagnifyGesture().onChanged { zoom = max(1, min(5, $0.magnification)) }.onEnded { _ in withAnimation { zoom = 1 } })
                        .listRowInsets(EdgeInsets())
                }
                Section("Text") {
                    ForEach(Array(page.lines.enumerated()), id: \.offset) { _, line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.translation ?? line.original)
                            if line.translation != nil { Text(line.original).font(.caption).foregroundStyle(.secondary) }
                        }
                        .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Page \(page.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Apple's document camera: finds each page's edges, straightens it and
/// takes pages one after another.
struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            parent.onScan((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.dismiss() }
    }
}
