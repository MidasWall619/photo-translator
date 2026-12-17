import AVKit
import SwiftUI

/// Every recording, newest first.
struct RecordingsView: View {
    @State private var recordings: [Recording] = []

    var body: some View {
        List {
            ForEach(recordings) { recording in
                NavigationLink(value: recording) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recording.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                        Text("\(Duration.seconds(recording.duration).formatted(.time(pattern: .minuteSecond))) · \(recording.entries.count) lines · \(recording.source) → \(recording.target)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { offsets in
                for i in offsets { RecordingStore.delete(recordings[i]) }
                recordings.remove(atOffsets: offsets)
            }
        }
        .overlay {
            if recordings.isEmpty {
                ContentUnavailableView("No recordings yet", systemImage: "film",
                                       description: Text("Press the red button on the Live screen to record a video with the translations painted on."))
            }
        }
        .navigationTitle("Recordings")
        .navigationDestination(for: Recording.self) { RecordingDetailView(recording: $0) }
        .onAppear { recordings = RecordingStore.all() }
    }
}

/// The video, with its transcript underneath. Tap a line to jump to it.
struct RecordingDetailView: View {
    let recording: Recording
    @State private var player: AVPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: player)
                .aspectRatio(9 / 16, contentMode: .fit)
                .frame(maxHeight: 360)
            List(recording.entries) { entry in
                Button {
                    player?.seek(to: CMTime(seconds: entry.start, preferredTimescale: 600))
                    player?.play()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(Duration.seconds(entry.start).formatted(.time(pattern: .minuteSecond)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.translation.isEmpty ? entry.original : entry.translation)
                            if !entry.translation.isEmpty {
                                Text(entry.original).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .overlay {
                if recording.entries.isEmpty {
                    ContentUnavailableView("Nothing was translated", systemImage: "text.viewfinder")
                }
            }
        }
        .navigationTitle(recording.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(items: [recording.video, recording.transcript, recording.subtitles]) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        .onAppear { player = AVPlayer(url: recording.video) }
        .onDisappear { player?.pause() }
    }
}
