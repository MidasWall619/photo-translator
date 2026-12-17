import PhotosUI
import SwiftUI

struct PickedPhoto: Identifiable, Hashable {
    let id = UUID()
    let image: UIImage
    static func == (a: PickedPhoto, b: PickedPhoto) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Choose a photo from the library, and say what language it's in. New photos are taken on the Live screen.
struct PhotoView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @AppStorage("sourceLanguage") private var source = ""    // empty: detect
    @State private var item: PhotosPickerItem?
    @State private var picked: PickedPhoto?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(.tint)
                Text("Translate a photo you already have")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)

                Picker("Written in", selection: $source) {
                    Text("Detect the language").tag("")
                    ForEach(Engine.languages) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu)

                PhotosPicker(selection: $item, matching: .images) {
                    Label("Choose a photo", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Spacer()
                Text("Translating into \(StandIns.displayName(target)). Change it under Languages.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Photo")
            .navigationDestination(item: $picked) { photo in
                ResultView(photo: photo.image, sourceID: source.isEmpty ? nil : source, target: target)
            }
            .onChange(of: item) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        picked = PickedPhoto(image: image)
                    }
                    item = nil
                }
            }
        }
    }
}
