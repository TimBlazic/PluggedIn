import DesignSystem
import SwiftUI

/// Copies text from the computer or sends it there, without opening its screen.
struct ClipboardRow: View {
    let model: ClipboardModel

    var body: some View {
        Menu {
            Button("Copy from computer", systemImage: "arrow.down.doc") {
                Task { await model.copyFromComputer() }
            }
            Button("Send to computer", systemImage: "arrow.up.doc") {
                Task { await model.send(UIPasteboard.general.string) }
            }
        } label: {
            ValueRow("Clipboard", value: model.outcome?.rawValue, opensMore: true)
        }
        .disabled(model.isWorking)
    }
}
