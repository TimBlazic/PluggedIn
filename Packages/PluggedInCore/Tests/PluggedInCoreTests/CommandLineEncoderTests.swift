import Foundation
import Testing

@testable import PluggedInCore

struct CommandLineEncoderTests {
    private static let awkward = [
        "plain", "two words", "", "it's", #"back\slash\"#, #"\'; echo hacked; '"#, "$(id)", "`id`",
        "*", "~", "-rf", "line\nbreak", "čšž 🙂", "!!",
    ]

    #if os(macOS)
        @Test(arguments: ["/bin/sh", "/bin/bash", "/bin/zsh"])
        func realShellsReceiveTheSameArguments(_ shell: String) throws {
            let command = RemoteCommand(.program("/usr/bin/printf", arguments: ["%s\\0"] + Self.awkward))
            let line = try CommandLineEncoder(platform: .macOS).commandLine(for: command)
            let output = try run(line, in: shell)
            #expect(output == Data(Self.awkward.map { $0 + "\0" }.joined().utf8))
        }

        /// Passes the line through standard input, because `Process` changes the Unicode form of arguments.
        private func run(_ line: String, in shell: String) throws -> Data {
            let process = Process()
            let input = Pipe()
            let output = Pipe()
            process.executableURL = URL(filePath: shell)
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(line.utf8))
            try input.fileHandleForWriting.close()
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            return data
        }
    #endif

    @Test func scriptsRunInShOnUnix() throws {
        let line = try CommandLineEncoder(platform: .linux).commandLine(for: .script("uptime | cat"))
        #expect(line == "'/bin/sh' '-c' 'uptime | cat'")
    }

    @Test func windowsCommandsAreEncoded() throws {
        let command = RemoteCommand.program("tool.exe", "it's", "a & b", "it\u{2019}s")
        let script = try decodedWindowsScript(for: command)
        #expect(script.contains("& 'tool.exe' 'it''s' 'a & b' 'it\u{2019}\u{2019}s';"))
    }

    @Test(arguments: ["", #"say "hi""#, #"C:\My Files\"#, "a\0b", "\"\u{301}"])
    func windowsRejectsArgumentsItWouldChange(_ argument: String) {
        #expect(throws: CommandEncodingError.unsupportedArgument) {
            try CommandLineEncoder(platform: .windows).commandLine(for: .program("tool.exe", argument))
        }
    }

    @Test func windowsRejectsCommandsThatAreTooLong() {
        let script = RemoteCommand.script(String(repeating: "x", count: 4000))
        #expect(throws: CommandEncodingError.tooLong) {
            try CommandLineEncoder(platform: .windows).commandLine(for: script)
        }
    }

    private func decodedWindowsScript(for command: RemoteCommand) throws -> String {
        let line = try CommandLineEncoder(platform: .windows).commandLine(for: command)
        let encoded = try #require(line.split(separator: " ").last)
        let data = try #require(Data(base64Encoded: String(encoded)))
        return try #require(String(data: data, encoding: .utf16LittleEndian))
    }
}
