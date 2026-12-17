import SwiftUI
import Translation

/// Which reader and translator each language uses, now and once the Mac test is done.
struct LanguagesView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @State private var status: [String: LanguageAvailability.Status] = [:]

    var body: some View {
        NavigationStack {
            List {
                Section("Translate into") {
                    Picker("Language", selection: $target) {
                        ForEach(StandIns.targets, id: \.self) { Text(StandIns.displayName($0)).tag($0) }
                    }
                }
                Section {
                    ForEach(Engine.languages) { language in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(language.name).font(.headline)
                                if language.experimental {
                                    Text("Experimental").font(.caption).padding(.horizontal, 6).background(.orange.opacity(0.2), in: Capsule())
                                }
                            }
                            Text("Today: \(today(language))").font(.subheadline)
                            Text("Planned: \(language.readers.joined(separator: ", ")) → \(language.translators.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Your languages")
                } footer: {
                    Text("The planned models run once the Mac test kit has picked a winner for each language. Until then, Apple's on-device reader and translator stand in.")
                }
            }
            .navigationTitle("Languages")
            .task(id: target) {
                for language in Engine.languages {
                    status[language.id] = await StandIns.status(from: language.id, to: target)
                }
            }
        }
    }

    private func today(_ language: EngineLanguage) -> String {
        let reads = StandIns.readerLanguages(for: language.id) != nil
        switch (reads, status[language.id]) {
        case (false, _): return "can't read it yet"
        case (true, .installed?): return "reads and translates, offline"
        case (true, .supported?): return "reads; translation downloads on first use"
        case (true, nil): return "checking…"
        default: return "reads only, no translator yet"
        }
    }
}
