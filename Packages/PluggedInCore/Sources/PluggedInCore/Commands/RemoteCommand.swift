import Foundation

/// Something to run on a computer.
public struct RemoteCommand: Hashable, Sendable {
    public enum Body: Hashable, Sendable {
        /// One program and its arguments. Arguments never pass through a shell unquoted, so a file name
        /// can't turn into a command.
        case program(String, arguments: [String])
        /// Script text in the computer's own language: `sh` on Mac and Linux, PowerShell on Windows.
        /// Insert values only through ``ShellQuoting``.
        case script(String)
    }

    public var body: Body
    /// Sent to the command's standard input, which is then closed. Use it for passwords, never arguments:
    /// other users of the computer can see those.
    public var standardInput: Secret?
    public var timeout: Duration
    /// A command that prints more than this fails, so a runaway one can't exhaust the phone's memory.
    public var maximumOutputBytes: Int

    public init(
        _ body: Body,
        standardInput: Secret? = nil,
        timeout: Duration = .seconds(30),
        maximumOutputBytes: Int = 4 * 1024 * 1024
    ) {
        self.body = body
        self.standardInput = standardInput
        self.timeout = timeout
        self.maximumOutputBytes = maximumOutputBytes
    }

    public static func program(_ name: String, _ arguments: String...) -> RemoteCommand {
        RemoteCommand(.program(name, arguments: arguments))
    }

    public static func script(_ text: String) -> RemoteCommand {
        RemoteCommand(.script(text))
    }
}

public struct CommandResult: Hashable, Sendable {
    /// `nil` when a signal ended the command or the computer reported no status.
    public var exitStatus: Int?
    public var standardOutput: Data
    public var standardError: Data

    public init(exitStatus: Int?, standardOutput: Data = Data(), standardError: Data = Data()) {
        self.exitStatus = exitStatus
        self.standardOutput = standardOutput
        self.standardError = standardError
    }

    public var isSuccess: Bool { exitStatus == 0 }
    public var outputText: String { String(decoding: standardOutput, as: UTF8.self) }
    public var errorText: String { String(decoding: standardError, as: UTF8.self) }
}
