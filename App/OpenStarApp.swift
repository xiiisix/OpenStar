import SwiftUI
import OpenStarUI

@main
struct OpenStarApp: App {
    var body: some Scene {
        WindowGroup {
            OpenStarEditorView()
                .ignoresSafeArea()
                .statusBarHidden(true)
                .preferredColorScheme(.light)
        }
    }
}
