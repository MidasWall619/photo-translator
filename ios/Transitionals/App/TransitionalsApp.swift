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
                    Tab("Photo", systemImage: "camera.viewfinder") { PhotoView() }
                    Tab("Type", systemImage: "keyboard") { TypeView() }
                    Tab("Languages", systemImage: "globe") { LanguagesView() }
                }
            }
        }
    }
}
