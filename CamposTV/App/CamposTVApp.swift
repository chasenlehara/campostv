import SwiftUI

@main
struct CamposTVApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(.white)
                .task { await model.start() }
                .onChange(of: scene) { _, now in if now != .active { model.saveNow() } }
        }
    }
}
