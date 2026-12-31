import PluggedInCore

struct SSHHostSession: HostSession {
    let connection: SSHConnection
    let platform: HostPlatform

    func run(_ command: RemoteCommand) async throws -> CommandResult {
        let line = try CommandLineEncoder(platform: platform).commandLine(for: command)
        let deadline = ContinuousClock.now + command.timeout
        let result = Deferred<CommandResult>()
        let channel = try await connection.openChannel(
            autoRead: true,
            within: min(command.timeout, connection.timing.channelLimit)
        ) {
            [
                ExecHandler(
                    input: command.standardInput,
                    outputLimit: command.maximumOutputBytes,
                    result: result
                )
            ]
        }
        channel.request(ExecHandler.request(for: line))
        do {
            return try await result.value(within: deadline - .now, on: channel.eventLoop)
        } catch {
            channel.request(ExecHandler.terminate)
            channel.close(promise: nil)
            throw error
        }
    }

    func openShell(size: TerminalSize, running command: RemoteCommand?) async throws -> any ShellChannel {
        let line = try command.map { try CommandLineEncoder(platform: platform).commandLine(for: $0) }
        return try await SSHShell.open(over: connection, platform: platform, size: size, running: line)
    }

    func openTunnel(to port: NetworkPort) async throws -> any Tunnel {
        try await SSHTunnel.open(over: connection, to: port)
    }

    func openFiles() async throws -> any RemoteFileSystem {
        try await SFTPFileSystem.open(over: connection, platform: platform)
    }

    func waitUntilClosed() async {
        await connection.waitUntilClosed()
    }

    func close() async {
        await connection.close()
    }
}
