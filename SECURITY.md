# Security

Please report a vulnerability privately with **Report a vulnerability** on this repository's Security tab, not in a public issue. Include the steps to reproduce it.

The rules the code must follow are in [the architecture](docs/architecture.md#security-rules).

## What the app does not protect against

- Someone who can unlock the phone and pass Face ID or the passcode has the same access as you to every paired computer.
- A computer that is already compromised can see whatever you type into it.
- Another account on a paired computer can take the port of its screen sharing while that is off, such as 5900 or 3389. The app would then show that program's screen and send it the screen password, whether you saved it or just typed it. Only open the screen of a computer whose accounts you trust.
- To unlock a Mac, the app types the saved password on its lock screen. It checks that the Mac is locked right before that, but if someone unlocks it in the same moment, the password can end up in the app that is open there.
- On Windows, the keys of all administrators are in one file, `administrators_authorized_keys`. A phone paired with one administrator can therefore log in as any administrator of that computer.
- On Windows, commands you run from the app can end up in PowerShell's log, which other people who use the computer may be able to read. Don't put passwords in them.
- `setup.sh` recognizes Tailscale by its addresses, `100.64.0.0/10` and `fd7a:115c:a1e0::/48`. Some internet providers and company networks use the first range too, and SSH then also accepts passwords from them.
- Deleting a computer in the app leaves the phone's public key on that computer. Run the setup script there with its undo option to remove it.
- Commands you save in the app are not in the phone's backups, so they don't move to a new phone.
