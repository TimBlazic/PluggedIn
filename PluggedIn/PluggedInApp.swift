import SwiftUI

@main
struct PluggedInApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel(dependencies: .forLaunch())
    @State private var privacyCover = PrivacyCover()

    var body: some Scene {
        WindowGroup {
            HostListView()
                .environment(model)
        }
        .onChange(of: scenePhase) {
            privacyCover.isShown = scenePhase != .active
        }
    }
}
