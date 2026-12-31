import Foundation
import Observation
import PluggedInCore

/// Tells the owner when work they left alone on a computer comes to an end.
///
/// The phone waits for the end itself, so no server is involved. When iOS stops the app or the connection is lost,
/// the watcher says so and looks again once the owner is back.
@MainActor
@Observable
public final class WorkWatcher {
    enum Answer: Equatable {
        case watching
        case nothingRuns
        case notAllowed
        case failed(TerminalProblem)
    }

    typealias Wait = @MainActor () async throws -> TerminalJob.Ending

    nonisolated public static let hostKey = "computer"

    /// The watched program on each computer.
    private(set) var programs: [Host.ID: String] = [:]
    /// Whether the app is open and unlocked. Connecting again may ask for Face ID, so it has to wait for that.
    public var isAppReady = true

    private let connector: any HostConnecting
    private let notices: any NoticePosting
    private let makeTime: @MainActor () -> any BackgroundTime
    private let sleep: TerminalModel.Sleep
    /// Computers whose owner already knows that watching stopped.
    @ObservationIgnored private var told: Set<Host.ID> = []
    @ObservationIgnored private var tasks: [Host.ID: Task<Void, Never>] = [:]

    public convenience init(connector: any HostConnecting) {
        self.init(connector: connector, notices: SystemNotices(), makeTime: ContinuedTime.init)
    }

    init(
        connector: any HostConnecting,
        notices: any NoticePosting,
        makeTime: @escaping @MainActor () -> any BackgroundTime,
        sleep: @escaping TerminalModel.Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.connector = connector
        self.notices = notices
        self.makeTime = makeTime
        self.sleep = sleep
    }

    /// Watches what runs in a kept terminal right now.
    func watch(_ kept: KeptTerminal, on host: Host) async -> Answer {
        guard await notices.isAllowed() else { return .notAllowed }
        do {
            let session = try await connector.connect(to: host)
            guard let job = try await TerminalJob.find(in: kept, over: session) else { return .nothingRuns }
            start(job.program, on: host) { [connector] in
                try await job.waitUntilDone(in: kept, over: connector.connect(to: host))
            }
            return .watching
        } catch {
            return .failed(TerminalProblem(error))
        }
    }

    /// Watches a command the app runs itself.
    func watch(_ commandLine: String, on host: Host, until wait: @escaping Wait) async -> Answer {
        guard await notices.isAllowed() else { return .notAllowed }
        start(TerminalJob(commandLine: commandLine).program, on: host, until: wait)
        return .watching
    }

    public func stopWatching(_ host: Host) {
        tasks.removeValue(forKey: host.id)?.cancel()
        programs[host.id] = nil
    }

    private func start(_ program: String, on host: Host, until wait: @escaping Wait) {
        stopWatching(host)
        programs[host.id] = program
        tasks[host.id] = Task { await follow(program, on: host, until: wait) }
    }

    private func follow(_ program: String, on host: Host, until wait: Wait) async {
        while !Task.isCancelled {
            let time = makeTime()
            told.remove(host.id)
            await time.begin(title: "Watching \(program)", subtitle: host.name) { [weak self] in
                self?.sayStopped(program, on: host)
            }
            do {
                let ending = try await wait()
                guard !Task.isCancelled else { return time.end() }
                await notices.post(.about(ending, of: program, on: host))
                time.end()
                break
            } catch {
                guard !Task.isCancelled else { return time.end() }
                let problem = TerminalProblem(error)
                if !isAppReady || !problem.isTemporary { sayStopped(program, on: host) }
                time.end()
                guard problem.isTemporary else { break }
            }
            repeat {
                guard (try? await sleep(.seconds(2))) != nil else { return }
            } while !isAppReady
        }
        guard !Task.isCancelled else { return }
        programs[host.id] = nil
        tasks[host.id] = nil
    }

    private func sayStopped(_ program: String, on host: Host) {
        guard programs[host.id] == program, told.insert(host.id).inserted else { return }
        let notice = Notice(
            title: "No longer watching \(program)",
            text: "It may still be running on \(host.name). Open Plugged In to check.",
            host: host.id
        )
        Task { [notices] in await notices.post(notice) }
    }
}

extension Notice {
    fileprivate static func about(_ ending: TerminalJob.Ending, of program: String, on host: Host) -> Notice {
        switch ending {
        case .finished: Notice(title: "\(program) finished", text: "On \(host.name)", host: host.id)
        case .waiting: Notice(title: "\(program) is waiting for you", text: "On \(host.name)", host: host.id)
        }
    }
}
