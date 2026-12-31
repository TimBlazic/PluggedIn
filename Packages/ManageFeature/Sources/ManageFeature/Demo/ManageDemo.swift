#if DEBUG
    import Foundation
    import PluggedInCore
    import UIKit

    /// Made-up answers for previews and the app's demo mode. Pass ``respond(_:_:)`` to `FakeHostConnector`.
    public enum ManageDemo {
        @Sendable
        public static func respond(_ host: Host, _ command: RemoteCommand) -> CommandResult {
            let system = host.platform.adapter
            if command == system.healthCommand { return output(health(of: host)) }
            if command == system.processListCommand { return output(processes(of: host.platform)) }
            if command == system.machineCommand { return output("") }
            if command == system.diskLockCommand { return output("filevault true\nversion 26.2\n") }
            if let clipboard = system.clipboard {
                if command == clipboard.read { return output("Text from \(host.name)") }
                if command.body == clipboard.write("").body { return output("") }
            }
            if case .script(let text) = command.body, text.contains("qlmanage") {
                return CommandResult(exitStatus: 0, standardOutput: thumbnail(wide: text.contains(".jpg")))
            }
            if case .script(let text) = command.body, !text.contains("pluggedin:") {
                return output("Demo computers don't run commands.\n")
            }
            return output(Reply.done.line + "\n")
        }

        /// A landscape or a page of text.
        private static func thumbnail(wide: Bool) -> Data {
            let size = wide ? CGSize(width: 180, height: 135) : CGSize(width: 135, height: 180)
            return UIGraphicsImageRenderer(size: size).pngData { context in
                (wide ? UIColor.systemTeal : .white).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                (wide ? UIColor.systemGreen : .lightGray).setFill()
                if wide {
                    context.cgContext.fillEllipse(in: CGRect(x: -40, y: 80, width: 260, height: 160))
                } else {
                    for line in 0..<9 {
                        context.fill(
                            CGRect(x: 18, y: 20 + line * 17, width: line % 4 == 3 ? 60 : 99, height: 6)
                        )
                    }
                }
            }
        }

        private static func output(_ text: String) -> CommandResult {
            CommandResult(exitStatus: 0, standardOutput: Data(text.utf8))
        }

        private static func health(of host: Host) -> String {
            switch host.platform {
            case .macOS:
                """
                CPU usage: 12.50% user, 6.25% sys, 81.25% idle
                memory 17179869184
                Mach Virtual Memory Statistics: (page size of 16384 bytes)
                Pages wired down:                             131072.
                Pages purgeable:                               16384.
                Anonymous pages:                              393216.
                Pages occupied by compressor:                 65536.
                disk /dev/disk3s5 482797652 271000000 190000000 59% /System/Volumes/Data
                boot { sec = 1700000000, usec = 0 } Tue Nov 14 22:13:20 2023
                now 1700273600
                \(host.shownMachine == .macBook ? " -InternalBattery-0 (id=1)\t82%; discharging; 5:10 remaining present: true" : "")
                """
            case .windows:
                """
                {"cpu":23,"memoryTotal":16777216,"memoryFree":7340032,"uptime":95400,"diskTotal":511000000000,\
                "diskFree":188000000000}
                """
            case .linux:
                """
                before cpu 100 0 50 1000 10 0 5 0 0 0
                after cpu 110 0 55 1180 10 0 5 0 0 0
                MemTotal: 8000000 kB
                MemAvailable: 5200000 kB
                uptime 2592000.50
                disk /dev/sda1 240000000 90000000 137000000 40% /
                """
            }
        }

        private static func processes(of platform: HostPlatform) -> String {
            let names = ["Editor", "Browser", "Music", "Backup"]
            switch platform {
            case .macOS:
                return names.enumerated().map { index, name in
                    "\(400 + index) Tue Nov 14 22:14:0\(index) 2023 \(12 - index * 3).5 \(204_800 / (index + 1)) "
                        + "/Applications/\(name).app/Contents/MacOS/\(name)"
                }.joined(separator: "\n")
            case .windows:
                let entries = names.enumerated().map { index, name in
                    #"{"id":\#(400 + index * 4),"name":"\#(name).exe","start":"1334\#(index)","#
                        + #""memory":\#(209_715_200 / (index + 1)),"cpu":\#(index)}"#
                }
                return #"{"processes":[\#(entries.joined(separator: ","))]}"#
            case .linux:
                let samples = [0, 1].map { sample in
                    "sample cpu \(100 + sample * 100) 0 0 0 0 0 0 0\n"
                        + names.enumerated().map { index, name in
                            "\(400 + index) (\(name.lowercased())) S 1 1 1 0 -1 0 0 0 0 0 \(sample * index) 0 0 0 20 0 1 "
                                + "0 \(900 + index) 0 \(25_600 / (index + 1))"
                        }.joined(separator: "\n")
                }
                return "page 4096\nprocessors 1\n" + samples.joined(separator: "\n")
            }
        }
    }
#endif
