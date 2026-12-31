import DesignSystem
import ManageFeature
import PluggedInCore
import SecureStore
import SwiftUI
import TerminalFeature

enum Route: Hashable {
    case computer(Host.ID)
    case screen(Host.ID)
    case terminal(Host.ID)
    case licenses
}

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalBarEdge) private var barEdge
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var columns: PageColumns?
    @AppStorage("lastComputer") private var lastComputer = ""
    @State private var home: HomeModel
    @State private var path: [Route] = []
    @State private var adding: Adding?
    @State private var hasLoadingFailed = false
    @State private var isSearching = false
    @State private var search = ""

    init(app: AppModel) {
        _home = State(initialValue: HomeModel(app: app))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    content
                    if !isSearching {
                        Button("Licenses") { path = [.licenses] }
                            .textRole(.status)
                            .foregroundStyle(.quietText)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 24)
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
            .safeAreaBar(edge: .top) {
                if barEdge == nil { header.padding(.bottom, 8) }
            }
            .scrollEdgeEffectStyle(.hard, for: .top)
            .background(.page)
            .refreshable { await home.refresh() }
            .toolbarVisibility(barEdge == nil ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                if barEdge != nil {
                    ToolbarItemGroup(placement: .primaryAction) { actions }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("Plugged In")
            .navigationDestination(for: Route.self, destination: destination)
            .sheet(item: $adding) { PairingView(app: app, adding: $0.computer) }
        }
        .tint(.ink)
        .task {
            await load()
            openTappedComputer()
        }
        .onChange(of: app.tappedComputer) { openTappedComputer() }
        .task(id: watched) {
            // Reading a computer uses the key, so while the app is locked it would ask for Face ID.
            if watched != nil { await home.watch() }
        }
        .task(id: watched != nil) {
            // iCloud Keychain doesn't tell apps when something arrives.
            while watched != nil {
                await app.readSharedComputers()
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            }
        }
        .alert(
            home.notice?.title ?? "",
            isPresented: Binding {
                home.notice != nil
            } set: {
                if !$0 { home.notice = nil }
            },
            presenting: home.notice
        ) { _ in
        } message: {
            Text($0.message)
        }
    }

    /// What to check now. A change, such as an added computer, starts the checks again.
    private var watched: [Host]? {
        scenePhase == .active && lock.state == .unlocked ? app.hosts : nil
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Plugged In").textRole(.header).accessibilityAddTraits(.isHeader)
            Spacer()
            actions
        }
        .buttonStyle(.round())
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var actions: some View {
        if !app.hosts.isEmpty {
            Button(
                isSearching ? "Stop searching" : "Search",
                systemImage: isSearching ? "xmark" : "magnifyingglass"
            ) {
                isSearching.toggle()
                search = ""
            }
        }
        Button("Add computer", systemImage: "plus") { adding = Adding() }
            .disabled(hasLoadingFailed)
    }

    @ViewBuilder
    private var content: some View {
        if hasLoadingFailed {
            HomeMessage(
                title: "Couldn't open your computers",
                text: "They're still on this iPhone.",
                action: "Try again"
            ) { Task { await load() } }
        } else if app.hosts.isEmpty {
            HomeMessage(
                title: "Add your first computer",
                text: "See its screen, use its terminal and manage it from here.",
                action: "Add computer"
            ) { adding = Adding() }
            foundComputers
        } else {
            if isSearching {
                SearchField(text: $search).avoidingVerticalFold()
            } else {
                let layout =
                    pageColumns.map { AnyLayout(HStackLayout(spacing: $0.spacing)) }
                    ?? AnyLayout(VStackLayout(alignment: .leading, spacing: 26))
                layout {
                    HomeSummary(statuses: app.hosts.map(home.status))
                        .frame(width: pageColumns?.leading, alignment: .leading)
                    if let host = lastHost {
                        Button("Continue on \(host.name)") {
                            path =
                                host.screen == nil
                                ? [.computer(host.id)] : [.computer(host.id), .screen(host.id)]
                        }
                        .buttonStyle(.wide(.main))
                    }
                }
                .padding(.horizontal, 20)
            }
            cards {
                ForEach(foundHosts) { host in
                    HostCard(
                        host: host,
                        status: home.status(of: host),
                        canWake: app.wakeHelper(for: host) != nil
                    ) {
                        path = [.computer(host.id)]
                    } wake: {
                        Task { await home.wake(host) }
                    }
                }
                if foundHosts.isEmpty {
                    Text("No computer has that name.")
                        .textRole(.body)
                        .foregroundStyle(.quietText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
            if !isSearching { foundComputers }
        }
    }

    @ViewBuilder
    private var foundComputers: some View {
        let computers = app.foundComputers.filter { !app.hiddenComputers.contains($0.id) }
        if !computers.isEmpty {
            cards {
                ForEach(computers) { computer in
                    FoundComputerRow(computer: computer) {
                        adding = Adding(computer: computer)
                    } hide: {
                        app.hide(computer)
                    }
                }
            }
        }
    }

    private func cards(@ViewBuilder _ cards: () -> some View) -> some View {
        LazyVGrid(columns: grid, spacing: 8, content: cards)
            .onGeometryChange(for: PageColumns?.self) { proxy in
                PageColumns(proxy, minimumWidth: 330, spacing: 16)
            } action: {
                columns = $0
            }
            .padding(.horizontal, 20)
    }

    private var pageColumns: PageColumns? {
        width == .regular && !typeSize.isAccessibilitySize ? columns : nil
    }

    private var grid: [GridItem] {
        guard let pageColumns else { return [GridItem(.flexible())] }
        return [
            GridItem(.fixed(pageColumns.leading), spacing: pageColumns.spacing),
            GridItem(.flexible()),
        ]
    }

    private var foundHosts: [Host] {
        search.isEmpty ? home.hosts : home.hosts.filter { $0.name.localizedStandardContains(search) }
    }

    private var lastHost: Host? {
        app.hosts.first { $0.id.uuidString == lastComputer && home.status(of: $0).isOn }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .computer(let id):
            if let host = app.hosts.first(where: { $0.id == id }) {
                HostDetailView(host: host) { path.append($0) }
                    .onAppear { lastComputer = id.uuidString }
            }
        case .screen(let id):
            if let host = app.hosts.first(where: { $0.id == id }) {
                RemoteScreenPage(host: host)
            }
        case .terminal(let id):
            if let host = app.hosts.first(where: { $0.id == id }) {
                TerminalScreen(host: host, connector: app.dependencies.sessions, watcher: app.watcher)
            }
        case .licenses:
            LicensesView()
        }
    }

    private func openTappedComputer() {
        guard let id = app.tappedComputer, app.hosts.contains(where: { $0.id == id }) else { return }
        app.tappedComputer = nil
        guard path.last != .terminal(id) else { return }
        path = [.computer(id), .terminal(id)]
    }

    private func load() async {
        do {
            try await app.load()
            hasLoadingFailed = false
        } catch {
            hasLoadingFailed = true
        }
    }
}

/// The sheet that adds a computer.
private struct Adding: Identifiable {
    let id = UUID()
    /// A Mac from iCloud, or `nil` to choose there.
    var computer: SharedComputer?
}

private struct HomeSummary: View {
    let statuses: [HostStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(first)
            if let second { Text(second).foregroundStyle(.summaryText) }
        }
        .textRole(.summary)
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private var first: String {
        let on = statuses.count(where: \.isOn)
        if on == 0 { return statuses.contains(.checking) ? "Checking…" : "No computers on" }
        return on == 1 ? "1 computer on" : "\(on) computers on"
    }

    private var second: String? {
        let asleep = statuses.count { $0 == .asleep || $0 == .waking }
        let unreachable = statuses.count { $0 == .unreachable }
        if asleep > 0 { return "\(asleep) asleep" }
        return unreachable > 0 ? "\(unreachable) out of reach" : nil
    }
}

private struct HomeMessage: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let action: LocalizedStringKey
    let perform: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).textRole(.summary)
                Text(text).textRole(.body).foregroundStyle(.quietText)
            }
            .padding(.horizontal, 4)
            Button(action, action: perform).buttonStyle(.wide(.main))
        }
        .padding(.horizontal, 20)
        .avoidingVerticalFold()
    }
}

private struct SearchField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Search computers", text: $text)
            .textRole(.body)
            .autocorrectionDisabled()
            .focused($isFocused)
            .padding(.horizontal, 22)
            .frame(minHeight: 56)
            .background(.quietFill, in: .capsule)
            .padding(.horizontal, 20)
            .onAppear { isFocused = true }
    }
}

#if DEBUG
    #Preview {
        let app = AppModel(dependencies: .demo())
        HomeView(app: app)
            .environment(app)
            .environment(AppLock(owner: FakeOwnerAuthenticator()))
    }
#endif
