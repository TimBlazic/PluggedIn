import PluggedInCore

/// The login the owner types for the computer's screen.
struct CredentialDraft {
    var username = ""
    var domain = ""
    var password = ""
    var isSaved = false

    let asksForUsername: Bool
    let asksForDomain: Bool
    let hint: String

    init(host: Host) {
        switch host.screen {
        case .rdp:
            asksForUsername = true
            asksForDomain = true
            hint = "Use the account you sign in to Windows with. A domain is only needed at work."
        case .vnc where host.platform == .macOS:
            asksForUsername = true
            asksForDomain = false
            hint = """
                Use your account on the Mac. If Screen Sharing has its own password, leave the user name \
                empty.
                """
        case .vnc, nil:
            asksForUsername = false
            asksForDomain = false
            hint = "Use the password from the VNC server's settings."
        }
        if asksForUsername { username = host.username }
    }

    var isComplete: Bool {
        // A VNC server can work without any password.
        !asksForUsername || !password.isEmpty
    }

    var credential: ScreenCredential {
        ScreenCredential(
            username: asksForUsername && !username.isEmpty ? username : nil,
            domain: asksForDomain && !domain.isEmpty ? domain : nil,
            password: Secret(password)
        )
    }
}
