import Foundation
import PluggedInCore

extension MacAdapter {
    var machineCommand: RemoteCommand {
        RemoteCommand(script: UnixScripts.prelude + "system_profiler SPHardwareDataType | grep 'Model Name:'")
    }

    func machineKind(from result: CommandResult) -> MachineKind? {
        let text = result.outputText
        return if text.contains("MacBook") {
            .macBook
        } else if text.contains("iMac") {
            .iMac
        } else if text.contains("Mac mini") || text.contains("Mac Studio") {
            .macMini
        } else {
            nil
        }
    }
}

extension WindowsAdapter {
    var machineCommand: RemoteCommand {
        RemoteCommand(script: "(Get-CimInstance Win32_SystemEnclosure).ChassisTypes")
    }

    func machineKind(from result: CommandResult) -> MachineKind? {
        switch MachineKind(chassis: result) {
        case .server: .desktop
        case let kind: kind
        }
    }
}

extension LinuxAdapter {
    /// A Raspberry Pi and most virtual computers have no such file or no useful number in it.
    var machineCommand: RemoteCommand {
        RemoteCommand(script: "cat /sys/class/dmi/id/chassis_type 2>/dev/null; exit 0")
    }

    func machineKind(from result: CommandResult) -> MachineKind? { MachineKind(chassis: result) }
}

extension MachineKind {
    /// Reads the chassis type from the SMBIOS standard, which Windows and Linux both report.
    fileprivate init?(chassis result: CommandResult) {
        guard let line = result.lines.first, let type = Int(line.trimmingCharacters(in: .whitespaces)) else {
            return nil
        }
        switch type {
        case 8...10, 14, 30...32: self = .laptop
        case 3...7, 13, 15, 16, 24, 35, 36: self = .desktop
        case 17, 23, 25, 28, 29: self = .server
        default: return nil
        }
    }
}
