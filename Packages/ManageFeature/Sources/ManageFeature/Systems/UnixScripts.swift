import PluggedInCore

/// Script parts that Mac and Linux share.
enum UnixScripts {
    /// English output with fixed formats, and the folders system tools live in, whatever the login shell set.
    static let prelude = """
        PATH=/usr/bin:/bin:/usr/sbin:/sbin:/run/wrappers/bin:/run/current-system/sw/bin:$PATH
        LC_ALL=C TZ=UTC0
        export PATH LC_ALL TZ

        """

    /// Wraps a script so it runs with the given rights.
    ///
    /// The password goes to `sudo` through standard input. `-k` makes `sudo` ignore and not extend an earlier
    /// login, so the password is always checked and grants nothing afterwards.
    static func command(_ body: String, as privilege: Privilege) -> RemoteCommand {
        let options: String
        var input: Secret?
        switch privilege {
        case .account:
            return RemoteCommand(script: prelude + body)
        case .administratorWithoutPassword:
            options = "-n"
        case .administrator(let password):
            options = "-k -S -p ''"
            var bytes = password.reveal()
            bytes.append(UInt8(ascii: "\n"))
            input = Secret(bytes)
        }
        let quoted = ShellQuoting.posix(prelude + "echo \(Reply.started.line)\nexec </dev/null\n" + body)
        let script = """
            if [ "$(id -u)" = 0 ]; then /bin/sh -c \(quoted)
            elif command -v sudo >/dev/null 2>&1; then sudo \(options) -- /bin/sh -c \(quoted)
            else echo \(Reply.noAdministratorTool.line)
            fi
            """
        return RemoteCommand(script: prelude + script, standardInput: input)
    }

    static func signal(_ force: Bool) -> String { force ? "KILL" : "TERM" }

    /// Sends the wake signal with whichever of Python and Perl is there.
    ///
    /// - Parameter addresses: A script that prints the broadcast address of each network.
    static func wake(_ address: MACAddress, broadcastAddresses addresses: String) -> RemoteCommand {
        let target = address.description.replacing(":", with: "")
        return RemoteCommand(
            script: prelude + """
                set -- \(target) 255.255.255.255 $(\(addresses))
                if command -v perl >/dev/null 2>&1; then perl -e \(ShellQuoting.posix(wakePerl)) "$@"
                elif command -v python3 >/dev/null 2>&1; then python3 -c \(ShellQuoting.posix(wakePython)) "$@"
                else echo \(Reply.unsupported.line)
                fi
                """
        )
    }

    private static let wakePerl = """
        use IO::Socket::INET;
        my $mac = pack("H12", shift);
        my $sent = 0;
        for my $address (@ARGV) {
            my $socket = IO::Socket::INET->new(Proto => "udp", PeerAddr => $address, PeerPort => 9, Broadcast => 1) or next;
            $sent++ if $socket->send((chr(255) x 6) . ($mac x 16));
        }
        print "\(Reply.done.line)\\n" if $sent;
        """

    private static let wakePython = """
        import socket, sys
        packet = b"\\xff" * 6 + bytes.fromhex(sys.argv[1]) * 16
        sent = 0
        for address in sys.argv[2:]:
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
                    s.sendto(packet, (address, 9))
                    sent += 1
            except OSError:
                pass
        if sent:
            print("\(Reply.done.line)")
        """

    /// Reads the size and free space from `df -kP`, whose device and folder names may contain spaces.
    static func diskUsage(fromLine line: some StringProtocol) -> Usage? {
        let words = line.split(separator: " ")
        guard let percent = words.lastIndex(where: { $0.hasSuffix("%") }), percent >= 3,
            let blocks = Int64(words[percent - 3]), let available = Int64(words[percent - 1])
        else { return nil }
        return Usage(total: blocks, free: available, unit: 1024)
    }
}
