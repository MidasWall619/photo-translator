import SwiftUI

/// One line: the original, the translation, how sure the app is, and any warnings.
struct LineDetailView: View {
    let line: PaintedLine
    let sourceName: String

    var body: some View {
        NavigationStack {
            List {
                Section("Original") {
                    Text(line.block.text).textSelection(.enabled)
                    if line.lowConfidence {
                        Label("The reader wasn't sure about this line. Check it against the photo.", systemImage: "questionmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
                Section("Translation") {
                    if let translation = line.translation {
                        Text(translation).textSelection(.enabled)
                        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = translation }
                    } else {
                        Text("Not translated").foregroundStyle(.secondary)
                    }
                    ForEach(line.warnings?.descriptions ?? [], id: \.self) {
                        Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
                Section("How it was done") {
                    LabeledContent("Language", value: line.detectedLanguage.map(StandIns.displayName) ?? sourceName)
                    LabeledContent("Reading confidence", value: line.block.confidence.formatted(.percent.precision(.fractionLength(0))))
                    LabeledContent("Read by", value: StandIns.readerName)
                    if line.translation != nil { LabeledContent("Translated by", value: StandIns.translatorName) }
                }
                Section {
                    Label("Second opinion", systemImage: "person.2")
                    Label("Cultural note", systemImage: "text.book.closed")
                } footer: {
                    Text("These arrive with the models chosen on the Mac.")
                }
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Line")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
