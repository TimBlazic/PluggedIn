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
        } else if text.contains("Mac mini") {
            .macMini
        } else if text.contains("Mac Studio") {
            .macStudio
        } else if text.contains("Mac Pro") {
            .macPro
        } else {
            nil
        }
    }
}

extension WindowsAdapter {
    var machineCommand: RemoteCommand {
        RemoteCommand(script: "(Get-CimInstance Win32_SystemEnclosure).ChassisTypes")
    }

    func machineKind(from result: CommandResult) -> MachineKind? { MachineKind(chassis: result) }
}

extension LinuxAdapter {
    /// A PC has the chassis type and a small board the model, which ends in a zero byte. Most virtual computers
    /// have neither.
    var machineCommand: RemoteCommand {
        RemoteCommand(
            script:
                "cat /sys/class/dmi/id/chassis_type /proc/device-tree/model 2>/dev/null | tr -d '\\000'; exit 0"
        )
    }

    func machineKind(from result: CommandResult) -> MachineKind? {
        result.outputText.hasPrefix("Raspberry Pi") ? .raspberryPi : MachineKind(chassis: result)
    }
}

extension MachineKind {
    /// Reads the chassis type from the SMBIOS standard, which Windows and Linux both report.
    fileprivate init?(chassis result: CommandResult) {
        guard let line = result.lines.first, let type = Int(line.trimmingCharacters(in: .whitespaces)) else {
            return nil
        }
        switch type {
        case 8...10, 14, 30...32: self = .laptop
        case 3...7, 13, 15, 16, 24: self = .desktop
        case 35, 36: self = .miniPC
        case 17, 23, 25, 28, 29: self = .server
        default: return nil
        }
    }
}
