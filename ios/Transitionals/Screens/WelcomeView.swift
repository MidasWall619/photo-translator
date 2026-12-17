import SwiftUI

/// First launch: choose the language to translate into.
struct WelcomeView: View {
    @AppStorage("targetLanguage") private var target = ""
    @State private var choice = Locale.current.language.languageCode?.identifier ?? "en"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Point at a sign, menu or inscription, and the translation is painted over the words. Everything happens on this phone.")
                }
                Section("Translate into") {
                    Picker("Language", selection: $choice) {
                        ForEach(StandIns.targets, id: \.self) { Text(StandIns.displayName($0)).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    Text("For now Transitionals uses Apple's built-in reader and translator. The best models for each language will replace them once they've been tested on the Mac.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Transitionals")
            .toolbar {
                Button("Start") { target = choice }.bold()
            }
            .onAppear { if !StandIns.targets.contains(choice) { choice = "en" } }
        }
    }
}
