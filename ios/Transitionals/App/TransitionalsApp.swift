import SwiftUI

@main
struct TransitionalsApp: App {
    @AppStorage("targetLanguage") private var target = ""

    var body: some Scene {
        WindowGroup {
            if target.isEmpty {
                WelcomeView()
            } else {
                TabView {
                    Tab("Live", systemImage: "camera.viewfinder") { LiveView() }
                    Tab("Photo", systemImage: "photo") { PhotoView() }
                    Tab("Recordings", systemImage: "film.stack") { NavigationStack { RecordingsView() } }
                    Tab("Type", systemImage: "keyboard") { TypeView() }
                    Tab("Languages", systemImage: "globe") { LanguagesView() }
                }
            }
        }
    }
}
