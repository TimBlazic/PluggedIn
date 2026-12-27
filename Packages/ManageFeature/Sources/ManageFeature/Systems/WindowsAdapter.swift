import Foundation
import PluggedInCore

/// Uses CIM classes, whose names are the same in every language, unlike performance counters.
///
/// Scripts stay short: an encoded one takes almost three times its length, and Windows allows 8191 characters.
struct WindowsAdapter: SystemAdapter {
    /// Programs on the desktop can't be reached from an SSH session, so Windows can only end them.
    let canAskToQuit = false

    // MARK: Health

    /// Each value is read on its own, because an account without administrator rights may not see all of them.
    let healthCommand = RemoteCommand(
        script: """
            $ErrorActionPreference='Stop'
            $r=@{}
            try{$o=Get-CimInstance Win32_OperatingSystem
            $r.memoryTotal=[long]$o.TotalVisibleMemorySize
            $r.memoryFree=[long]$o.FreePhysicalMemory
            $r.uptime=[long]($o.LocalDateTime-$o.LastBootUpTime).TotalSeconds}catch{}
            try{$r.cpu=[double](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
            }catch{try{$r.cpu=[double](Get-CimInstance Win32_Processor|Measure-Object LoadPercentage -Average).Average}catch{}}
            try{$d=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
            $r.diskTotal=[long]$d.Size
            $r.diskFree=[long]$d.FreeSpace}catch{}
            try{$b=Get-CimInstance Win32_Battery|Select-Object -First 1
            if($b){$r.battery=[int]$b.EstimatedChargeRemaining
            $r.batteryStatus=[int]$b.BatteryStatus}}catch{}
            $r|ConvertTo-Json -Compress
            """,
        timeout: .seconds(45)
    )

    private struct Health: Decodable {
        var cpu: Double?
        var memoryTotal: Int64?
        var memoryFree: Int64?
        var uptime: Double?
        var diskTotal: Int64?
        var diskFree: Int64?
        var battery: Double?
        var batteryStatus: Int?
    }

    func health(from result: CommandResult) throws -> HealthReading {
        let values = try decode(Health.self, from: result)
        var reading = HealthReading()
        reading.cpu = values.cpu.flatMap { Fraction($0 / 100) }
        reading.uptime = values.uptime.flatMap { Uptime(seconds: $0) }
        if let total = values.memoryTotal, let free = values.memoryFree {
            reading.memory = Usage(total: total, free: free, unit: 1024)
        }
        if let total = values.diskTotal, let free = values.diskFree {
            reading.disk = Usage(total: total, free: free, unit: 1)
        }
        if let level = values.battery {
            // 1 is discharging, 4 and 5 are low and critical while discharging.
            let isDischarging = [1, 4, 5].contains(values.batteryStatus)
            reading.battery = Battery(percent: level, isPluggedIn: !isDischarging)
        }
        return try reading.checked()
    }

    // MARK: Processes

    let processListCommand = RemoteCommand(
        script: """
            $ErrorActionPreference='Stop'
            $u=@{}
            try{Get-CimInstance Win32_PerfFormattedData_PerfProc_Process|ForEach-Object{$u[[int]$_.IDProcess]=[double]$_.PercentProcessorTime}}catch{}
            $l=@(Get-CimInstance Win32_Process|Where-Object{$_.CreationDate -and $_.ProcessId -gt 4}|ForEach-Object{
            @{id=[int]$_.ProcessId;name=[string]$_.Name;start=[string]$_.CreationDate.ToFileTimeUtc();memory=[long]$_.WorkingSetSize;cpu=$u[[int]$_.ProcessId]}})
            @{processes=$l}|ConvertTo-Json -Compress -Depth 3
            """,
        timeout: .seconds(45)
    )

    private struct ProcessList: Decodable {
        struct Entry: Decodable {
            var id: Int
            var name: String
            var start: String
            var memory: Int64?
            var cpu: Double?
        }
        var processes: [Entry]
    }

    func processes(from result: CommandResult) throws -> [RemoteProcess] {
        let list = try decode(ProcessList.self, from: result).processes
        guard !list.isEmpty else { throw ManageError.unexpectedOutput }
        return list.map {
            RemoteProcess(
                id: $0.id,
                startMark: $0.start,
                name: $0.name,
                cpuPercent: $0.cpu,
                memory: $0.memory
            )
        }
    }

    /// Opening the process first keeps Windows from giving its number to another one during the check.
    func endCommand(for process: RemoteProcess, force: Bool, as privilege: Privilege) -> RemoteCommand {
        RemoteCommand(
            script: """
                $ErrorActionPreference='Stop'
                try{$p=Get-Process -Id \(process.id)}catch{'\(Reply.gone.line)';exit}
                try{$null=$p.Handle}catch{'\(Reply.denied.line)';exit}
                $c=Get-CimInstance Win32_Process -Filter 'ProcessId=\(process.id)'
                if(!$c){'\(Reply.gone.line)';exit}
                if([string]$c.CreationDate.ToFileTimeUtc() -ne \(ShellQuoting.powerShell(process.startMark))){'\(Reply.changed.line)';exit}
                try{$p.Kill();'\(Reply.done.line)'}catch{'\(Reply.denied.line)'}
                """
        )
    }

    // MARK: Power

    /// An administrator's SSH session on Windows already has full rights, and nobody else can get them.
    func initialPrivilege(for action: PowerAction) -> Privilege { .account }

    /// The five seconds let the answer arrive before the connection ends. They also make Windows close every
    /// program, instead of waiting for one with unsaved work.
    func powerCommand(for action: PowerAction, as privilege: Privilege) -> RemoteCommand {
        switch action {
        case .lock: RemoteCommand(script: Self.lock)
        case .sleep: RemoteCommand(script: Self.sleep)
        case .restart: RemoteCommand(script: Self.shutdown("/r"))
        case .shutDown: RemoteCommand(script: Self.shutdown("/s"))
        }
    }

    private static func shutdown(_ option: String) -> String {
        "shutdown.exe \(option) /t 5;if($LASTEXITCODE -eq 0){'\(Reply.done.line)'}else{exit 1}"
    }

    private static let sleep = """
        Add-Type -AssemblyName System.Windows.Forms
        if([Windows.Forms.Application]::SetSuspendState('Suspend',$false,$false)){'\(Reply.done.line)'}else{'\(Reply.unsupported.line)'}
        """

    /// `LockWorkStation` works only for programs on the desktop. Disconnecting the desktop session leaves
    /// everything running and shows the sign-in screen. The session's state is read again to be sure.
    private static let lock = """
        $ErrorActionPreference='Stop'
        $t=Add-Type -Name W -Namespace P -PassThru -MemberDefinition '
        [DllImport("wtsapi32.dll")]public static extern bool WTSDisconnectSession(IntPtr h,int s,bool w);
        [DllImport("wtsapi32.dll")]static extern bool WTSQuerySessionInformationW(IntPtr h,int s,int c,out IntPtr b,out int n);
        [DllImport("wtsapi32.dll")]static extern void WTSFreeMemory(IntPtr b);
        public static int State(int s){IntPtr b;int n;if(!WTSQuerySessionInformationW(IntPtr.Zero,s,8,out b,out n))return -1;
        int v=System.Runtime.InteropServices.Marshal.ReadInt32(b);WTSFreeMemory(b);return v;}'
        $a=@(Get-Process explorer -ErrorAction SilentlyContinue|Select-Object -ExpandProperty SessionId -Unique|Where-Object{$t::State($_) -eq 0})
        if(!$a){'\(Reply.noSession.line)';exit}
        $a|ForEach-Object{$null=$t::WTSDisconnectSession([IntPtr]::Zero,$_,$true)}
        Start-Sleep 1
        if(@($a|Where-Object{$t::State($_) -in 0,-1}).Count){'\(Reply.denied.line)'}else{'\(Reply.done.line)'}
        """

    let diskLockCommand: RemoteCommand? = nil

    // MARK: Wake

    /// Sends from each network address in turn. Windows otherwise picks one network for a broadcast.
    func wakeCommand(for address: MACAddress) -> RemoteCommand {
        let bytes = address.bytes.map(String.init).joined(separator: ",")
        return RemoteCommand(
            script: """
                [byte[]]$p=(,255*6)+(@(\(bytes))*16)
                $n=0
                [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()|Where-Object{$_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback'}|ForEach-Object{$_.GetIPProperties().UnicastAddresses}|Where-Object{$_.Address.AddressFamily -eq 'InterNetwork'}|ForEach-Object{
                try{$c=New-Object Net.Sockets.UdpClient (New-Object Net.IPEndPoint $_.Address,0)
                $c.EnableBroadcast=$true
                if($c.Send($p,$p.Length,'255.255.255.255',9) -eq $p.Length){$n++}
                $c.Close()}catch{}}
                if($n){'\(Reply.done.line)'}else{exit 1}
                """
        )
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from result: CommandResult) throws -> Value {
        guard let line = result.lines.last(where: { $0.hasPrefix("{") }),
            let value = try? JSONDecoder().decode(type, from: Data(line.utf8))
        else { throw ManageError.unexpectedOutput }
        return value
    }
}
