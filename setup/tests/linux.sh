#!/bin/bash
#
# Runs setup, a second setup and undo in a fresh container with systemd.
# Usage: bash linux.sh IMAGE OUTPUT_FILE

set -euo pipefail

image="$1"
output="$2"
folder="$(cd "$(dirname "$0")/.." && pwd)"
tag="pluggedin-setup-test:${image//[^a-z0-9.]/-}"

docker build -q -t "$tag" --build-arg "IMAGE=$image" "$folder/tests" >/dev/null
container="$(docker run -d --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup \
    --tmpfs /run --tmpfs /tmp -v "$folder:/setup:ro" "$tag")"
trap 'docker rm -f "$container" >/dev/null' EXIT

as_ana() { docker exec -u ana -w /home/ana "$container" "$@"; }
as_root() { docker exec "$container" "$@"; }
fail() {
    echo "FAILED on $image: $*" >&2
    exit 1
}
installed_tools() { as_root sh -c 'command -v qrencode; command -v sshd; true'; }

# Logs in with a password from the given address of this computer.
can_log_in_from() {
    as_ana sshpass -p correct-horse ssh -b "$1" -o StrictHostKeyChecking=no -o ConnectTimeout=5 \
        -o PubkeyAuthentication=no ana@"$1" true 2>/dev/null
}

for _ in $(seq 30); do
    as_root systemctl list-units >/dev/null 2>&1 && break
    sleep 1
done
as_root ip address replace 100.100.100.100/32 dev lo
as_root ip address replace 192.0.2.10/32 dev lo
tools_before="$(installed_tools)"

as_ana bash /setup/setup.sh --yes --screen off >"$output" 2>"$output.notes" ||
    fail "setup stopped: $(tail -n 20 "$output" "$output.notes")"
! grep "SSH here" "$output.notes" || fail "setup found a problem with SSH"
can_log_in_from 100.100.100.100 || fail "no login over Tailscale"
! can_log_in_from 192.0.2.10 || fail "a password worked from the local network"

changes="$(as_root cat /var/lib/pluggedin-setup/changes)"
as_ana bash /setup/setup.sh --yes --screen off | cmp - <(grep -vE '^(Installing|Turning on) ' "$output") ||
    fail "a second run shows something else"
[ "$changes" = "$(as_root cat /var/lib/pluggedin-setup/changes)" ] || fail "a second run changed something"

as_ana sh -c 'mkdir -p -m 700 .ssh && printf "%s\n" \
    "ecdsa-sha2-nistp256 AAAA pluggedin-phone" "ssh-ed25519 AAAA laptop" >.ssh/authorized_keys'
as_ana bash /setup/setup.sh --undo --yes >/dev/null
[ "$(as_ana cat .ssh/authorized_keys)" = "ssh-ed25519 AAAA laptop" ] || fail "undo left the wrong keys"
! can_log_in_from 100.100.100.100 || fail "SSH is still on after undo"
! as_root test -e /etc/ssh/sshd_config.d/10-pluggedin.conf || fail "undo left the SSH rules"
! as_root test -e /var/lib/pluggedin-setup || fail "undo left its notes"
[ "$tools_before" = "$(installed_tools)" ] || fail "undo left a package it installed"
echo "Passed on $image"
