import PluggedInCore
import ScreenFeature
import SwiftUI

struct RemoteScreenPage: View {
    @Environment(AppModel.self) private var model
    let host: Host

    var body: some View {
        RemoteScreen(
            host: host,
            connector: model.dependencies.sessions,
            credentials: model.dependencies.credentials,
            engines: model.dependencies.screenEngines,
            unlockOwner: model.dependencies.unlockOwner
        )
    }
}
