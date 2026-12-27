import Foundation
import PluggedInCore
import Testing

@testable import ManageFeature

struct PrivilegeAndWakeTests {
    @Test(arguments: [HostPlatform.macOS, .linux])
    func sendsThePasswordOnlyThroughStandardInput(_ platform: HostPlatform) throws {
        let command = platform.adapter.powerCommand(
            for: .restart,
            as: .administrator(password: Secret("p@ss'word"))
        )
        #expect(command.standardInput == Secret("p@ss'word\n"))
        let line = try CommandLineEncoder(platform: platform).commandLine(for: command)
        #expect(!line.contains("p@ss"))
        #expect(command.text.contains("sudo -k -S -p '' -- /bin/sh -c "))
    }

    @Test func neverWaitsForAPasswordItDoesNotHave() {
        let command = MacAdapter().powerCommand(for: .restart, as: .administratorWithoutPassword)
        #expect(command.standardInput == nil)
        #expect(command.text.contains("sudo -n -- /bin/sh -c "))
    }

    @Test(arguments: HostPlatform.allCases)
    func buildsTheWakeSignal(_ platform: HostPlatform) throws {
        let address = try #require(MACAddress("0a:1b:2c:3d:4e:ff"))
        let text = platform.adapter.wakeCommand(for: address).text
        #expect(text.contains(platform == .windows ? "10,27,44,61,78,255" : "0a1b2c3d4eff"))
        #expect(text.contains("255.255.255.255"))
    }

    @Test func explainsWhyAdministratorRightsWereRefused() {
        let cases = [
            (
                "Sorry, try again.\nsudo: no password was provided",
                "The computer didn't accept that password."
            ),
            ("ana is not in the sudoers file.", "Your account isn't an administrator of this computer."),
        ]
        for (error, message) in cases {
            #expect(
                AdministratorFailure.error(for: output("", error: error, exitStatus: 1)) == .failed(message)
            )
        }
        #expect(AdministratorFailure.error(for: output("")) == .unexpectedOutput)
        #expect(
            AdministratorFailure.error(for: output("pluggedin:started\n", error: "shutdown: failed\n"))
                == .failed("shutdown: failed")
        )
    }
}
