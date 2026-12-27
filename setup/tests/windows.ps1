# Runs setup, a second setup and undo on this computer. Meant for a disposable machine.
param([Parameter(Mandatory)][string]$OutputFolder)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Setup = Join-Path (Split-Path $PSScriptRoot) 'setup.ps1'
$ChangesKey = 'HKLM:\SOFTWARE\PluggedInSetup'
$TerminalServer = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
[Environment]::SetEnvironmentVariable('Path', "$PSScriptRoot;$machinePath", 'Machine')

function Assert([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "FAILED: $Message" }
}

function Invoke-SetupScript([string]$File, [hashtable]$Options) {
    $lines = & $Setup -Yes -User ana @Options 6>&1 | ForEach-Object { "$_" }
    [IO.File]::WriteAllLines((Join-Path $OutputFolder $File), [string[]]$lines)
    $lines
}

function Read-Bytes($Stream, [int]$Count) {
    $bytes = New-Object byte[] $Count
    $read = 0
    while ($read -lt $Count) {
        $received = $Stream.Read($bytes, $read, $Count - $read)
        if ($received -eq 0) { throw 'The VNC server closed the connection.' }
        $read += $received
    }
    , $bytes
}

# Logs in the way a VNC viewer does (RFC 6143, section 7).
function Test-VncLogin([string]$Password) {
    $client = New-Object Net.Sockets.TcpClient '127.0.0.1', 5900
    try {
        $stream = $client.GetStream()
        Read-Bytes $stream 12 | Out-Null
        $stream.Write([Text.Encoding]::ASCII.GetBytes("RFB 003.008`n"), 0, 12)
        $types = Read-Bytes $stream (Read-Bytes $stream 1)[0]
        Assert (($types -contains 2) -and ($types -notcontains 1)) "VNC offers security types $types"
        $stream.WriteByte(2)

        $des = [Security.Cryptography.DES]::Create()
        $des.Mode = 'ECB'
        $des.Padding = 'None'
        $des.Key = [byte[]]($Password.PadRight(8, [char]0).ToCharArray() | ForEach-Object {
                $bits = [Convert]::ToString([int]$_, 2).PadLeft(8, '0').ToCharArray()
                [Array]::Reverse($bits)
                [Convert]::ToByte(-join $bits, 2)
            })
        $answer = $des.CreateEncryptor().TransformFinalBlock((Read-Bytes $stream 16), 0, 16)
        $stream.Write($answer, 0, 16)
        (Read-Bytes $stream 4)[3] -eq 0
    } finally {
        $client.Dispose()
    }
}

# Start from a computer that has neither SSH nor Remote Desktop.
Get-WindowsCapability -Online -Name 'OpenSSH.Server*' | Where-Object State -EQ 'Installed' |
    Remove-WindowsCapability -Online | Out-Null
$sshd = Get-CimInstance Win32_Service -Filter "Name='sshd'"
if ($sshd) {
    Write-Host "Windows kept $($sshd.PathName), so this run doesn't cover installing it."
    Stop-Service sshd -Force
    Set-Service sshd -StartupType Manual
}
Set-ItemProperty $TerminalServer fDenyTSConnections 1

$password = ConvertTo-SecureString "Aa1!$([guid]::NewGuid())" -AsPlainText -Force
New-LocalUser ana -Password $password | Out-Null
Add-LocalGroupMember -SID S-1-5-32-544 -Member ana

$first = Invoke-SetupScript 'windows-vnc.txt' @{ Screen = 'Vnc' }
$changes = Get-ItemProperty $ChangesKey | Out-String

Get-ItemProperty $ChangesKey | Out-Host
Get-NetFirewallRule | Where-Object DisplayName -Like '*SSH*' | Format-Table Name, Enabled, Profile | Out-Host
Assert ((Get-Service sshd).Status -eq 'Running') 'SSH is off'
Assert (@(Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue |
            Where-Object Enabled -EQ 'True').Count -eq 0) 'SSH is open to the local network'
$ranges = (Get-NetFirewallRule -Name 'PluggedIn-SSH-In' | Get-NetFirewallAddressFilter).RemoteAddress
Assert (@($ranges).Count -eq 2) "SSH is open to $ranges"

$key = Join-Path $env:TEMP 'phone'
cmd /c "ssh-keygen -q -t ecdsa -N `"`" -C pluggedin-phone -f `"$key`""
Add-Content "$env:ProgramData\ssh\administrators_authorized_keys" (Get-Content "$key.pub")
$answer = ssh -i $key -o BatchMode=yes -o StrictHostKeyChecking=accept-new ana@127.0.0.1 whoami
Assert ("$answer" -like '*\ana') "the phone's key didn't work: $answer"

$screenPassword = ($first | Select-String '^Screen password:\s+(\S+)').Matches[0].Groups[1].Value
Assert (Test-VncLogin $screenPassword) 'the screen password is wrong'
Assert (-not (Test-VncLogin 'wrong')) 'VNC accepts any password'
$listeners = @(Get-NetTCPConnection -State Listen -LocalPort 5900 | ForEach-Object LocalAddress)
Assert (@($listeners | Where-Object { $_ -notin '127.0.0.1', '::1' }).Count -eq 0) "VNC listens on $listeners"

$second = Invoke-SetupScript 'windows-vnc.txt' @{ Screen = 'Vnc' }
Assert ((($first -match '\S') | Select-Object -Last 30 | Out-String) -eq
    (($second -match '\S') | Select-Object -Last 30 | Out-String)) 'a second run shows something else'
Assert ($changes -eq (Get-ItemProperty $ChangesKey | Out-String)) 'a second run changed something'

Invoke-SetupScript 'undo.txt' @{ Undo = $true } | Out-Host
Assert (-not (Get-Service tvnserver -ErrorAction SilentlyContinue)) 'undo left TightVNC'
$sshd = Get-Service sshd -ErrorAction SilentlyContinue
Assert (-not $sshd -or $sshd.Status -ne 'Running') 'undo left SSH on'
Assert (-not (Get-NetFirewallRule -Name 'PluggedIn-SSH-In' -ErrorAction SilentlyContinue)) 'undo left a firewall rule'
Assert (-not (Select-String 'pluggedin-' "$env:ProgramData\ssh\administrators_authorized_keys" -Quiet)) 'undo left a phone'
Assert (-not (Test-Path $ChangesKey)) 'undo left its notes'

Invoke-SetupScript 'windows-rdp.txt' @{ Screen = 'Rdp' } | Out-Null
Assert ((Get-ItemProperty $TerminalServer).fDenyTSConnections -eq 0) 'Remote Desktop is off'
Invoke-SetupScript 'undo.txt' @{ Undo = $true } | Out-Host
Assert ((Get-ItemProperty $TerminalServer).fDenyTSConnections -eq 1) 'undo left Remote Desktop on'
Remove-Item (Join-Path $OutputFolder 'undo.txt')
Write-Host 'Passed on Windows'
