import DesignSystem
import PluggedInCore
import SwiftUI

/// One computer: how it's doing and everything the owner can do with it.
public struct ComputerScreen: View {
    private enum Page: Hashable {
        case files
        case processes
        case commands
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var columns: PageColumns?
    @State private var health: HealthModel
    @State private var power: PowerModel
    @State private var wake: WakeModel
    @State private var runs: CommandsModel
    @State private var clipboard: ClipboardModel
    @State private var attempt = 0
    @State private var isShowingPower = false
    @State private var command = ""
    @State private var page: Page?
    private let host: Host
    private let runner: HostRunner
    private let commands: SavedCommandStore
    private let choosePicture: (() -> Void)?
    private let openScreen: (() -> Void)?
    private let openTerminal: () -> Void

    /// - Parameters:
    ///   - wakeHelper: The computer `host.wake.helper` refers to. Without it, waking is explained but off.
    ///   - reachability: Tells when a computer that was sent a wake signal answers.
    ///   - commands: Where the owner's scripts are kept.
    ///   - choosePicture: Called when the owner taps the picture.
    ///   - openScreen: `nil` when screen sharing isn't set up.
    public init(
        host: Host,
        connector: any HostConnecting,
        wakeHelper: Host? = nil,
        reachability: any HostReachabilityChecking = TCPReachabilityChecker(),
        commands: SavedCommandStore = .shared,
        choosePicture: (() -> Void)? = nil,
        openScreen: (() -> Void)? = nil,
        openTerminal: @escaping () -> Void
    ) {
        let runner = HostRunner(host: host, connector: connector)
        self.host = host
        self.runner = runner
        self.commands = commands
        self.choosePicture = choosePicture
        self.openScreen = openScreen
        self.openTerminal = openTerminal
        _health = State(initialValue: HealthModel(runner: runner))
        _power = State(initialValue: PowerModel(runner: runner))
        _clipboard = State(initialValue: ClipboardModel(runner: runner))
        _runs = State(initialValue: CommandsModel(runner: runner, store: commands))
        _wake = State(
            initialValue: WakeModel(
                host: host,
                helper: wakeHelper,
                connector: connector,
                reachability: reachability
            )
        )
    }

    public var body: some View {
        ScrollView {
            let pair = width == .regular && !typeSize.isAccessibilitySize ? columns : nil
            let layout =
                pair.map { AnyLayout(HStackLayout(alignment: .top, spacing: $0.spacing)) }
                ?? AnyLayout(VStackLayout(alignment: .leading, spacing: 26))
            layout {
                overview.frame(width: pair?.leading)
                details.frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: PageColumns?.self) { proxy in
                PageColumns(proxy, minimumWidth: 320, spacing: 32)
            } action: {
                columns = $0
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .background(.page)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { runBar }
        .navigationTitle(host.name)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.accessibilityHidden(true) } }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $page) { page in
            switch page {
            case .files: FilesScreen(runner: runner)
            case .processes: ProcessesScreen(runner: runner)
            case .commands: CommandsScreen(runner: runner, store: commands)
            }
        }
        .sheet(isPresented: $isShowingPower) { PowerSheet(model: power) }
        .commandOutput(of: runs)
        .alert($wake.notice)
        .alert($clipboard.notice)
        .task(id: Watch(isActive: scenePhase == .active, attempt: attempt)) {
            guard scenePhase == .active else { return }
            await health.watch()
        }
        .onChange(of: wake.state) { if wake.state == .awake { attempt += 1 } }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture.frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text(host.name)
                    .textRole(.computerName)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                status.textRole(.body).foregroundStyle(.quietText)
            }
            .padding(.top, 12)
            actions.padding(.top, 26)
        }
    }

    @ViewBuilder
    private var picture: some View {
        let picture = MachinePicture(host.shownMachine, isAsleep: health.problem != nil).frame(maxWidth: 244)
        if let choosePicture {
            Button(action: choosePicture) { picture.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityLabel("Change picture")
        } else {
            picture
        }
    }

    private var status: StatusLine {
        if let problem = health.problem { return StatusLine(.off, problem.title) }
        guard let reading = health.reading else { return StatusLine(.off, "Connecting") }
        guard let uptime = reading.uptime else { return StatusLine(.on, "On") }
        let time = uptime.duration.formatted(
            .units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 1)
        )
        return StatusLine(.on, "On for \(time)")
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 4) { actionButtons }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), alignment: .top)], spacing: 16) {
                actionButtons
            }
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if let openScreen {
            RoundAction("Screen", "display", isProminent: true, perform: openScreen)
        }
        RoundAction("Terminal", "terminal", isProminent: openScreen == nil, perform: openTerminal)
        RoundAction("Files", "folder") { page = .files }
        RoundAction("Power", "power") { isShowingPower = true }
    }

    @ViewBuilder
    private var details: some View {
        if let problem = health.problem {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: problem.message).textRole(.body).foregroundStyle(.quietText)
                VStack(spacing: 10) {
                    if host.wake != nil, problem.canRetry {
                        WakeButton(model: wake)
                    }
                    if problem.canRetry {
                        Button("Try again") { attempt += 1 }.buttonStyle(.wide(.second))
                    }
                }
            }
        } else {
            VStack(spacing: 0) {
                VitalRows(reading: health.reading)
                Button {
                    page = .processes
                } label: {
                    ValueRow("Processes", opensMore: true)
                }
                Button {
                    page = .commands
                } label: {
                    ValueRow("Saved commands", opensMore: true)
                }
                if clipboard.isAvailable { ClipboardRow(model: clipboard) }
            }
            .buttonStyle(.plain)
        }
    }

    private var runBar: some View {
        BottomBar("Run on \(host.name)", text: $command, submit: run) {
            Button("Run", systemImage: "arrow.up", action: run)
                .buttonStyle(.round(44, isProminent: true))
                .disabled(isCommandEmpty)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.asciiCapable)
        .submitLabel(.go)
    }

    private var isCommandEmpty: Bool { command.allSatisfy(\.isWhitespace) }

    private func run() {
        guard !isCommandEmpty else { return }
        runs.start(SavedCommand(hostID: host.id, name: command, script: command))
        command = ""
    }

    /// Restarts the readings when the app comes back or the owner tries again.
    private struct Watch: Equatable {
        var isActive: Bool
        var attempt: Int
    }
}

private struct RoundAction: View {
    private let title: LocalizedStringKey
    private let symbol: String
    private let isProminent: Bool
    private let perform: () -> Void

    init(
        _ title: LocalizedStringKey,
        _ symbol: String,
        isProminent: Bool = false,
        perform: @escaping () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.isProminent = isProminent
        self.perform = perform
    }

    var body: some View {
        VStack(spacing: 8) {
            Button(title, systemImage: symbol, action: perform)
                .buttonStyle(.round(64, isProminent: isProminent))
            Text(title)
                .textRole(.caption)
                .foregroundStyle(.ink)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            ComputerScreen(
                host: Host.samples[0],
                connector: FakeHostConnector(handler: ManageDemo.respond),
                openScreen: {},
                openTerminal: {}
            )
        }
    }
#endif
