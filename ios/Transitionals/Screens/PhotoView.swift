import PhotosUI
import SwiftUI

struct PickedPhoto: Identifiable, Hashable {
    let id = UUID()
    let image: UIImage
    static func == (a: PickedPhoto, b: PickedPhoto) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Take or choose a photo, and say what language it's in.
struct PhotoView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @AppStorage("sourceLanguage") private var source = ""    // empty: detect
    @State private var item: PhotosPickerItem?
    @State private var picked: PickedPhoto?
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(.tint)
                Text("Photograph a sign, menu or inscription")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)

                Picker("Written in", selection: $source) {
                    Text("Detect the language").tag("")
                    ForEach(Engine.languages) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu)

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: {
                        Label("Take a photo", systemImage: "camera").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                PhotosPicker(selection: $item, matching: .images) {
                    Label("Choose a photo", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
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
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in picked = PickedPhoto(image: image) }.ignoresSafeArea()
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

/// The system camera, for one photo at a time.
struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
