import DesignSystem
import SwiftUI

struct ScreenFailureView: View {
    let failure: ScreenFailure
    let reconnect: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(failure.title, systemImage: failure.symbol)
        } description: {
            Text(failure.message)
            if let fingerprint = failure.presentedFingerprint {
                Text("It showed this fingerprint:\n\(fingerprint.description)")
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        } actions: {
            if failure.canReconnect {
                Button("Reconnect", action: reconnect)
                    .buttonStyle(.wide(.main))
            }
        }
    }
}
