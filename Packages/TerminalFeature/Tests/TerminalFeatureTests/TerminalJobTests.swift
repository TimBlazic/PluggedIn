import Testing

@testable import TerminalFeature

struct TerminalJobTests {
    @Test(arguments: [
        ("sleep 7", "sleep"),
        ("/usr/bin/make -j8 all", "make"),
        ("npm run build", "npm"),
        ("node /opt/homebrew/bin/codex --model x", "codex"),
        ("/bin/sh ./deploy.sh --token secret", "deploy"),
        ("python3 -m http.server", "python3"),
        ("claude", "claude"),
        ("", "The command"),
        ("a\u{202e}b", "ab"),
    ])
    func namesOnlyTheProgram(commandLine: String, program: String) {
        #expect(TerminalJob(commandLine: commandLine).program == program)
    }

    @Test func knowsAgents() {
        #expect(TerminalJob(commandLine: "node /usr/local/bin/claude").isAgent)
        #expect(!TerminalJob(commandLine: "make").isAgent)
    }
}
