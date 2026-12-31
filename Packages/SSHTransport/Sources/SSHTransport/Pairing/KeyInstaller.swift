import PluggedInCore

/// Adds this device's public key to the keys a computer accepts. Running it again changes nothing.
struct KeyInstaller {
    private let line: String
    private let pattern: String

    init(publicKey: DevicePublicKey, deviceName: String) {
        line = publicKey.authorizedKeysLine(deviceName: deviceName)
        pattern = publicKey.authorizedKeyPattern
    }

    func install(over session: SSHHostSession) async throws {
        let result = try await session.run(command(for: session.platform))
        guard result.isSuccess else {
            throw RemoteFileError.failed(message: "The computer couldn’t save this device’s key.")
        }
    }

    func command(for platform: HostPlatform) -> RemoteCommand {
        switch platform {
        case .macOS, .linux: .script(posixScript)
        case .windows: .script(windowsScript)
        }
    }

    /// OpenSSH ignores the file if other users could change it or its folder. `restorecon` does the same job
    /// for systems with SELinux.
    private var posixScript: String {
        """
        set -eu
        umask 077
        line=\(ShellQuoting.posix(line))
        pattern=\(ShellQuoting.posix(pattern))
        folder="$HOME/.ssh"
        file="$folder/authorized_keys"
        [ -d "$folder" ] || mkdir "$folder"
        [ -e "$file" ] || : >> "$file"
        chmod u+rwx,go-w "$folder"
        chmod u+rw,go-w "$file"
        LC_ALL=C grep -Eq "$pattern" "$file" || {
            [ "$?" -eq 1 ] || exit 1
            if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then
                line="
        $line"
            fi
            printf '%s\\n' "$line" >> "$file"
        }
        if command -v restorecon > /dev/null 2>&1; then
            restorecon -F "$folder" "$file" > /dev/null 2>&1 || :
        fi
        """
    }

    /// Windows keeps the keys of all administrators in one file that only administrators may open, unless the
    /// owner removed that rule from `sshd_config`. Groups are named by their identifiers, because their names
    /// are translated. The setup script normally creates that file, so its permissions are set only when it is
    /// missing, before the key goes in. See https://learn.microsoft.com/windows-server/administration/openssh/openssh_keymanagement
    private var windowsScript: String {
        """
        $ErrorActionPreference='Stop'
        $line=\(ShellQuoting.powerShell(line))
        $pattern=\(ShellQuoting.powerShell(pattern))
        $ssh="$env:ProgramData\\ssh"
        $shared=[bool]((whoami.exe /groups) -match 'S-1-5-32-544\\b')
        if($shared -and (Test-Path "$ssh\\sshd_config")){
        $shared=[bool](Select-String "$ssh\\sshd_config" -Pattern '^\\s*AuthorizedKeysFile\\s.*administrators_authorized_keys')
        }
        if($shared){
        $file="$ssh\\administrators_authorized_keys"
        if(-not (Test-Path $file)){
        [IO.File]::Open($file,'CreateNew').Close()
        icacls.exe $file /inheritance:r /grant '*S-1-5-32-544:F' '*S-1-5-18:F' | Out-Null
        if($LASTEXITCODE){Remove-Item $file;exit 1}
        }
        }else{
        $folder="$env:USERPROFILE\\.ssh"
        [void][IO.Directory]::CreateDirectory($folder)
        $file="$folder\\authorized_keys"
        }
        $old=[byte[]]@()
        if([IO.File]::Exists($file)){$old=[IO.File]::ReadAllBytes($file)}
        $text=[Text.Encoding]::ASCII.GetString($old)
        if(-not ($text.Split([char]10) -cmatch $pattern)){
        $new="$line`n"
        if($old.Length -and $old[-1] -ne 10){$new="`n$new"}
        $bytes=[Text.Encoding]::ASCII.GetBytes($new)
        $stream=[IO.File]::Open($file,'Append')
        $stream.Write($bytes,0,$bytes.Length)
        $stream.Close()
        }
        exit 0
        """
    }
}
