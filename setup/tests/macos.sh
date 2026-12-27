#!/bin/bash
#
# Runs setup, a second setup and undo on this Mac. Meant for a disposable machine.
# Usage: bash macos.sh OUTPUT_FILE

set -euo pipefail

output="$1"
folder="$(cd "$(dirname "$0")/.." && pwd)"
setup="$folder/setup.sh"
export PATH="$folder/tests:$PATH"

fail() {
    echo "FAILED: $*" >&2
    exit 1
}
ssh_is_on() { launchctl print system/com.openssh.sshd >/dev/null 2>&1; }
qr_code() { grep '[▀▄█]' "$1" | tr -d '\r'; }

# Does what the owner does in System Settings, because a terminal without Full Disk Access can't.
owner_turns_off_ssh() {
    sudo launchctl bootout system/com.openssh.sshd
    sudo launchctl disable system/com.openssh.sshd
}

! ssh_is_on || owner_turns_off_ssh
! ssh_is_on || fail "the test needs Remote Login to start off"

SETUP="$setup" /usr/bin/expect >"$output" <<'EXPECT' || fail "setup stopped: $(cat "$output")"
set timeout 60
proc stuck {} { puts "\nThe test got no answer it knows."; exit 1 }
spawn /bin/bash $env(SETUP)
expect "Continue?" {} default stuck
send "y\r"
expect {
    "Turn on Remote Login" {
        expect "Press Return" {} default stuck
        exec sudo launchctl enable system/com.openssh.sshd
        exec sudo launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist
        send "\r"
        exp_continue
    }
    "Turn on Screen Sharing" {
        expect "Press Return" {} default stuck
        send "s\r"
        exp_continue
    }
    timeout stuck
    eof {}
}
exit [lindex [wait] 3]
EXPECT

ssh_is_on || fail "Remote Login is off"
! grep "SSH here" "$output" || fail "setup found a problem with SSH"
key="$(ssh-keyscan -t ed25519 127.0.0.1 2>/dev/null | ssh-keygen -lf - | awk '{ print $2 }')"
grep -qF "$key" "$output" || fail "the code has a different host key"

/bin/bash "$setup" --yes >"$output.second"
[ "$(qr_code "$output")" = "$(qr_code "$output.second")" ] || fail "a second run shows another code"

if /bin/bash "$setup" --undo --yes; then
    ! ssh_is_on || fail "undo said it was done with Remote Login still on"
else
    owner_turns_off_ssh
    /bin/bash "$setup" --undo --yes
fi
[ ! -e /etc/ssh/sshd_config.d/10-pluggedin.conf ] || fail "undo left the SSH rules"
[ ! -e /var/db/pluggedin-setup ] || fail "undo left its notes"
echo "Passed on macOS $(sw_vers -productVersion)"
