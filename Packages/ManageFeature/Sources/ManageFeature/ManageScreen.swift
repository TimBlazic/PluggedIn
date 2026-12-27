import PluggedInCore
import SwiftUI

/// The computer's health, processes, files, power and saved commands.
public struct ManageScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var health: HealthModel
    @State private var power: PowerModel
    @State private var wake: WakeModel
    @State private var attempt = 0
    private let runner: HostRunner
    private let commands: SavedCommandStore

    /// - Parameters:
    ///   - wakeHelper: The computer `host.wake.helper` refers to. Without it, waking is explained but off.
    ///   - reachability: Tells when a computer that was sent a wake signal answers.
    ///   - commands: Where the owner's scripts are kept.
    public init(
        host: Host,
        connector: any HostConnecting,
        wakeHelper: Host? = nil,
        reachability: any HostReachabilityChecking = TCPReachabilityChecker(),
        commands: SavedCommandStore = .shared
    ) {
        let runner = HostRunner(host: host, connector: connector)
        self.runner = runner
        self.commands = commands
        _health = State(initialValue: HealthModel(runner: runner))
        _power = State(initialValue: PowerModel(runner: runner))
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
        List {
            HealthSection(model: health) { attempt += 1 }
            Section {
                NavigationLink {
                    ProcessesScreen(runner: runner)
                } label: {
                    Label("Processes", systemImage: "list.bullet.rectangle")
                }
                NavigationLink {
                    FilesScreen(runner: runner)
                } label: {
                    Label("Files", systemImage: "folder")
                }
                NavigationLink {
                    CommandsScreen(runner: runner, store: commands)
                } label: {
                    Label("Commands", systemImage: "terminal")
                }
            }
            PowerSection(model: power)
            if runner.host.wake != nil {
                WakeSection(model: wake)
            }
        }
        .navigationTitle(runner.host.name)
        .modifier(PowerAlerts(model: power))
        .alert($wake.notice)
        .task(id: Watch(isActive: scenePhase == .active, attempt: attempt)) {
            guard scenePhase == .active else { return }
            await health.watch()
        }
    }

    /// Restarts the readings when the app comes back or the owner tries again.
    private struct Watch: Equatable {
        var isActive: Bool
        var attempt: Int
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            ManageScreen(
                host: Host.samples[0],
                connector: FakeHostConnector(handler: ManageDemo.respond)
            )
        }
    }
#endif
