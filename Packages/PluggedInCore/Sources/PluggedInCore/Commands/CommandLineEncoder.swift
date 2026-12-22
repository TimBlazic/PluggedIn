import Foundation

/// Builds the single string an SSH `exec` request carries, which the computer's login shell then parses.
public struct CommandLineEncoder: Sendable {
    /// The longest command line `cmd.exe` accepts, the default shell of OpenSSH on Windows.
    static let windowsLimit = 8191

    private let platform: HostPlatform

    public init(platform: HostPlatform) {
        self.platform = platform
    }

    public func commandLine(for command: RemoteCommand) throws(CommandEncodingError) -> String {
        switch platform {
        case .macOS, .linux: try posixCommandLine(for: command.body)
        case .windows: try windowsCommandLine(for: command.body)
        }
    }

    private func posixCommandLine(for body: RemoteCommand.Body) throws(CommandEncodingError) -> String {
        let words: [String]
        switch body {
        case .program(let name, let arguments): words = [name] + arguments
        case .script(let text): words = ["/bin/sh", "-c", text]
        }
        guard !words.contains(where: { $0.utf8.contains(0) }) else { throw .unsupportedArgument }
        return words.map(ShellQuoting.posix).joined(separator: " ")
    }

    /// Encodes the command in base64, so it survives whichever shell the computer is set to use.
    private func windowsCommandLine(for body: RemoteCommand.Body) throws(CommandEncodingError) -> String {
        var script = "$ProgressPreference='SilentlyContinue';[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
        switch body {
        case .program(let name, let arguments):
            guard arguments.allSatisfy(Self.survivesWindowsPowerShell), !name.utf8.contains(0) else {
                throw .unsupportedArgument
            }
            let words = ([name] + arguments).map(ShellQuoting.powerShell).joined(separator: " ")
            script += "$ErrorActionPreference='Stop';& \(words);exit $LASTEXITCODE"
        case .script(let text):
            script += text
        }
        let encoded = script.data(using: .utf16LittleEndian)?.base64EncodedString() ?? ""
        let line = "powershell.exe -NoProfile -NonInteractive -EncodedCommand \(encoded)"
        guard line.utf8.count <= Self.windowsLimit else { throw .tooLong }
        return line
    }

    /// Windows PowerShell 5.1 doesn't escape these when it starts a program, so the program would receive
    /// different arguments than intended.
    private static func survivesWindowsPowerShell(_ argument: String) -> Bool {
        let bytes = argument.utf8
        let endsQuoteEarly =
            bytes.last == UInt8(ascii: "\\")
            && argument.unicodeScalars.contains(where: \.properties.isWhitespace)
        return !bytes.isEmpty && !bytes.contains(UInt8(ascii: "\"")) && !bytes.contains(0) && !endsQuoteEarly
    }
}

public enum CommandEncodingError: Error, Equatable, Sendable {
    /// An argument can't be passed to this kind of computer without changing its meaning.
    case unsupportedArgument
    case tooLong
}
