import DesignSystem
import PluggedInCore
import SwiftUI

/// The app's only window: an iPhone that asks, what this Mac still needs, or that it is ready.
public struct CompanionView: View {
    @Environment(CompanionModel.self) private var model
    @State private var removing: AllowedPhone?
    private let loginItem: any LoginItem

    public init(loginItem: any LoginItem) {
        self.loginItem = loginItem
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            SocketShape()
                .fill(.ink, style: FillStyle(eoFill: true))
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            if let request = model.waiting.first {
                RequestView(request: request)
            } else {
                status
                if !model.phones.isEmpty { phones }
                VStack(alignment: .leading, spacing: 0) {
                    SettingRow(
                        "Show this Mac on your iPhones",
                        isOn: Binding {
                            model.isSharing
                        } set: { isOn in
                            Task { await model.setSharing(isOn) }
                        }
                    )
                    LoginItemRow(item: loginItem)
                }
            }
        }
        .padding(28)
        .frame(width: 440, alignment: .leading)
        .background(.page)
        .alert(
            model.problem?.title ?? "",
            isPresented: Binding {
                model.problem != nil
            } set: {
                if !$0 { model.problem = nil }
            },
            presenting: model.problem
        ) { _ in
        } message: {
            Text($0.message)
        }
        .confirmationDialog(
            "Remove this iPhone?",
            isPresented: Binding {
                removing != nil
            } set: {
                if !$0 { removing = nil }
            },
            presenting: removing
        ) { phone in
            Button("Remove", role: .destructive) { Task { await model.remove(phone) } }
        } message: { phone in
            Text(
                phone.wasPairedBefore
                    ? "It disappears from this list but can still connect, because Plugged In didn't add its key. To stop that, delete the key's line from .ssh/authorized_keys in your home folder."
                    : "It can't connect to this Mac anymore. A connection that is open now stays open until it ends."
            )
        }
    }

    @ViewBuilder
    private var status: some View {
        if let report = model.report {
            if !model.isSharing {
                Message(
                    "This Mac is hidden",
                    "New iPhones can't find it. The ones you allowed still work."
                )
            } else if model.isReady {
                Message(
                    "\(report.name) is ready",
                    model.isKeychainAvailable
                        ? "Open Plugged In on your iPhone and add this Mac. Both need the same Apple Account, with Passwords & Keychain turned on in iCloud settings."
                        : "The Keychain can't be read right now, so new iPhones have to wait."
                )
            } else {
                Message("Get this Mac ready", "Your iPhone needs these to connect.")
            }
            if model.isSharing { RequirementList(report: report) }
        } else {
            Message("Checking this Mac", "This takes a moment.")
        }
    }

    private var phones: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Allowed iPhones").textRole(.header).foregroundStyle(.ink)
            ForEach(model.phones) { phone in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(phone.name).textRole(.body).foregroundStyle(.ink)
                        Text("Code \(phone.checkCode)").textRole(.status).foregroundStyle(.quietText)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Remove") { removing = phone }
                        .buttonStyle(.small(.second))
                        .disabled(model.isAnswering)
                }
                .frame(minHeight: 54)
            }
        }
    }
}

private struct RequestView: View {
    @Environment(CompanionModel.self) private var model
    let request: PairingRequest

    var body: some View {
        Message(
            "Allow this \(request.deviceName)?",
            "It will be able to control this Mac. Allow it only if it shows the same code:"
        )
        Text(verbatim: request.key.checkCode)
            .font(.system(size: 34, weight: .medium, design: .monospaced))
            .foregroundStyle(.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(.quietFill, in: .rect(cornerRadius: 20))
        VStack(spacing: 10) {
            Button("Allow") { Task { await model.allow(request) } }.buttonStyle(.wide(.main))
            Button("Don't allow") { Task { await model.decline(request) } }.buttonStyle(.wide(.second))
        }
        .disabled(model.isAnswering)
    }
}

private struct Message: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    init(_ title: LocalizedStringKey, _ text: LocalizedStringKey) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .textRole(.stepTitle)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(text).textRole(.body).foregroundStyle(.quietText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct RequirementList: View {
    let report: ComputerReport

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch report.tailscale {
            case .connected:
                RequirementRow("Tailscale", .on, "Connected")
            case .disconnected:
                RequirementRow(
                    "Tailscale",
                    .off,
                    "Not connected",
                    action: "Open",
                    link: "file:///Applications/Tailscale.app"
                )
            case .missing:
                RequirementRow(
                    "Tailscale",
                    .off,
                    "Not installed",
                    action: "Get",
                    link: "https://tailscale.com/download"
                )
            }
            if report.isRemoteLoginOn, report.mayLogIn {
                RequirementRow("Remote Login", .on, "On")
            } else {
                RequirementRow(
                    "Remote Login",
                    .off,
                    report.isRemoteLoginOn ? "Doesn't allow \(report.username)" : "Off",
                    action: "Settings",
                    link: Self.sharingSettings
                )
            }
            if report.isRemoteManagementOn {
                RequirementRow(
                    "Screen Sharing",
                    .busy,
                    "Remote Management may refuse your password",
                    action: "Settings",
                    link: Self.sharingSettings
                )
            } else if report.isScreenSharingOn {
                RequirementRow("Screen Sharing", .on, "On")
            } else {
                RequirementRow(
                    "Screen Sharing",
                    .off,
                    "Off, needed only to see the screen",
                    action: "Settings",
                    link: Self.sharingSettings
                )
            }
        }
    }

    private static let sharingSettings = "x-apple.systempreferences:com.apple.Sharing-Settings.extension"
}

private struct RequirementRow: View {
    @Environment(\.openURL) private var openURL
    private let name: String
    private let dot: StatusLine.Dot
    private let status: String
    private let action: String?
    private let link: String?

    init(_ name: String, _ dot: StatusLine.Dot, _ status: String, action: String? = nil, link: String? = nil)
    {
        self.name = name
        self.dot = dot
        self.status = status
        self.action = action
        self.link = link
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textRole(.body).foregroundStyle(.ink)
                StatusLine(dot, status).textRole(.status).foregroundStyle(.quietText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let action, let url = link.flatMap(URL.init(string:)) {
                Button(action) { openURL(url) }
                    .buttonStyle(.small(.second))
                    .accessibilityLabel("\(action), \(name)")
            }
        }
        .frame(minHeight: 60)
    }
}

private struct SettingRow: View {
    private let name: LocalizedStringKey
    @Binding private var isOn: Bool

    init(_ name: LocalizedStringKey, isOn: Binding<Bool>) {
        self.name = name
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(name).textRole(.body).foregroundStyle(.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(.statusOn)
        .frame(minHeight: 44)
    }
}

private struct LoginItemRow: View {
    let item: any LoginItem
    @State private var isOn = false

    var body: some View {
        SettingRow(
            "Open when you log in",
            isOn: Binding {
                isOn
            } set: {
                item.setOn($0)
                isOn = item.isOn
            }
        )
        .onAppear { isOn = item.isOn }
    }
}

extension CompanionModel.Problem {
    var title: String {
        switch self {
        case .notConfirmed: "Couldn't confirm it's you"
        case .noPassword: "This account has no password"
        case .requestGone: "The iPhone stopped asking"
        case .keyNotSaved: "The iPhone couldn't be allowed"
        case .keyNotRemoved: "The iPhone couldn't be removed"
        case .keyStillThere: "The iPhone can still connect"
        case .notSaved: "The change couldn't be saved"
        case .stateUnreadable: "The settings can't be read"
        }
    }

    var message: String {
        switch self {
        case .notConfirmed: "The iPhone wasn't allowed. Try again with Touch ID or your password."
        case .noPassword: "Set a password for your Mac account first."
        case .requestGone: "Add this Mac on the iPhone again."
        case .keyNotSaved: "Check that you can change the file .ssh/authorized_keys in your home folder."
        case .keyNotRemoved:
            "It can still connect. Check that you can change the file .ssh/authorized_keys in your home folder."
        case .keyStillThere:
            "Its key is also on a line that Plugged In didn't add. To stop it, delete that line from .ssh/authorized_keys in your home folder."
        case .notSaved: "Try again."
        case .stateUnreadable:
            "No iPhone can be added. The file is companion.json in Library/Application Support/Plugged In."
        }
    }
}
