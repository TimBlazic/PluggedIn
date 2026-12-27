import PluggedInCore
import Testing

@testable import ManageFeature

struct MachineKindTests {
    @Test(arguments: [
        ("      Model Name: Mac mini\n", MachineKind.macMini),
        ("      Model Name: MacBook Pro\n", .macBook),
        ("      Model Name: iMac\n", .iMac),
        ("      Model Name: Mac Pro\n", nil),
        ("", nil),
    ])
    func readsMacModels(text: String, kind: MachineKind?) {
        #expect(MacAdapter().machineKind(from: output(text)) == kind)
    }

    @Test(arguments: [
        ("10\r\n", MachineKind.laptop), ("3\n", .desktop), ("23\n", .server), ("1\n", nil), ("", nil),
    ])
    func readsChassisTypes(text: String, kind: MachineKind?) {
        #expect(LinuxAdapter().machineKind(from: output(text)) == kind)
    }

    @Test func windowsServersLookLikeDesktops() {
        #expect(WindowsAdapter().machineKind(from: output("23\r\n")) == .desktop)
    }

    @Test func readsVitals() async throws {
        let reader = HostStatusReader(connector: FakeHostConnector(handler: ManageDemo.respond))
        let vitals = try await reader.vitals(of: Host.samples[3])
        #expect(vitals.battery == 0.82)
        #expect(vitals.uptime != nil)
    }
}
