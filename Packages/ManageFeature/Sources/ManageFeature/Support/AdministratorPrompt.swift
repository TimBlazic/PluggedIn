import PluggedInCore
import SwiftUI

/// Asks for the computer's password for one action. The text is cleared as soon as the alert closes.
private struct AdministratorPrompt: ViewModifier {
    @Binding var isPresented: Bool
    let hostName: String
    let submit: (Secret) -> Void

    @State private var password = ""

    func body(content: Content) -> some View {
        content.alert("Administrator password", isPresented: $isPresented) {
            SecureField("Password", text: $password)
                .textContentType(.password)
            Button("Cancel", role: .cancel) { password = "" }
            Button("Continue") {
                let secret = Secret(password)
                password = ""
                submit(secret)
            }
        } message: {
            Text("\(hostName) needs your account's password for this. It's used once and not saved.")
        }
        .onChange(of: isPresented) { password = "" }
    }
}

extension View {
    func administratorPrompt(
        isPresented: Binding<Bool>,
        hostName: String,
        submit: @escaping (Secret) -> Void
    ) -> some View {
        modifier(AdministratorPrompt(isPresented: isPresented, hostName: hostName, submit: submit))
    }
}
