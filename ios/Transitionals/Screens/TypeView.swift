import SwiftUI
import Translation

/// Typed or pasted text, and a rune keyboard.
struct TypeView: View {
    @AppStorage("targetLanguage") private var target = "en"
    @AppStorage("typedSource") private var source = ""    // empty: detect
    @State private var text = ""
    @State private var translation: String?
    @State private var warnings: Warnings?
    @State private var problem: String?
    @State private var configuration: TranslationSession.Configuration?
    @State private var showRunes = false

    /// Younger Futhark first, then the Elder Futhark runes it lacks.
    private static let runeKeys = Array("ᚠᚢᚦᚬᚱᚴᚼᚾᛁᛅᛋᛏᛒᛘᛚᛦ᛫ᚨᚲᚷᚹᚺᛃᛇᛈᛉᛊᛖᛗᛜᛞᛟ").map(String.init)

    private var runes: RuneReading? {
        guard text.unicodeScalars.contains(where: { (0x16A0...0x16FF).contains($0.value) }) else { return nil }
        return Engine.readRunes(text)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Written in", selection: $source) {
                        Text("Detect the language").tag("")
                        ForEach(Engine.languages) { Text($0.name).tag($0.id) }
                    }
                    TextField("Type or paste text", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                    Toggle("Rune keyboard", isOn: $showRunes)
                    if showRunes { runeKeyboard }
                }

                if let runes {
                    Section("Runes as letters") {
                        Text(runes.plain).font(.title3.italic()).textSelection(.enabled)
                        let unsure = runes.letters.filter { $0.readings.count > 1 }
                        if !unsure.isEmpty {
                            ForEach(Array(Set(unsure)).sorted { $0.source < $1.source }, id: \.self) { letter in
                                LabeledContent(letter.source, value: letter.readings.joined(separator: " or "))
                            }
                        }
                    }
                }

                Section {
                    Button("Translate into \(StandIns.displayName(target))") { translate() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let translation {
                        Text(translation).textSelection(.enabled)
                        ForEach(warnings?.descriptions ?? [], id: \.self) {
                            Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }
                    if let problem { Text(problem).foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Type")
            .translationTask(configuration) { session in
                do {
                    let response = try await session.translate(text)
                    translation = response.targetText
                    warnings = Engine.check(source: text, translation: response.targetText)
                } catch {
                    problem = "Translating failed: \(error.localizedDescription)"
                }
                configuration = nil
            }
        }
    }

    private var runeKeyboard: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 6) {
            ForEach(Self.runeKeys, id: \.self) { rune in
                Button(rune) { text += rune }
                    .font(.title2)
                    .buttonStyle(.bordered)
            }
            Button("⌫") { if !text.isEmpty { text.removeLast() } }.buttonStyle(.bordered)
        }
    }

    private func translate() {
        translation = nil
        warnings = nil
        problem = nil
        let id: String? = source.isEmpty ? nil : source
        guard StandIns.canTranslate(id) else {
            let name = Engine.languages.first { $0.id == id }?.name ?? "this language"
            problem = "There's no translator for \(name) on the phone yet. It arrives with the models chosen on the Mac."
            return
        }
        configuration = TranslationSession.Configuration(source: StandIns.translationLanguage(for: id),
                                                         target: Locale.Language(identifier: target))
    }
}
