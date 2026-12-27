import DesignSystem
import SwiftUI

struct WakeButton: View {
    let model: WakeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Wake") { Task { await model.wake() } }
                .buttonStyle(.wide(.main))
                .disabled(model.helper == nil || model.isBusy)
            Text(footer).textRole(.status).foregroundStyle(.quietText)
        }
    }

    private var footer: LocalizedStringKey {
        guard let helper = model.helper else {
            return
                "Waking needs another paired computer on the same network. Choose one in this computer's settings."
        }
        return switch model.state {
        case .idle: "\(helper.name) sends the wake signal, so it has to be on."
        case .sending: "Asking \(helper.name)…"
        case .waiting: "Signal sent. Waiting for \(model.host.name) to answer…"
        case .awake: "\(model.host.name) is awake."
        case .noAnswer:
            "Signal sent, but \(model.host.name) hasn't answered. It may need waking turned on in its settings."
        }
    }
}
