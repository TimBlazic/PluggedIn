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
- Deleting a computer in the app leaves the phone's public key on that computer. Run the setup script there with its undo option to remove it, or remove the iPhone in the Mac app if you allowed it there.
- With the Mac app, your iPhone trusts what iCloud Keychain says about your Macs, including their identity. Someone who controls another device on your Apple Account could offer your iPhone a computer of their own there. They can't get into your Mac that way, because every iPhone still needs your Touch ID or password on it.
- The Mac app doesn't change how your Mac accepts logins. Remote Login that you turn on yourself accepts passwords from every network the Mac is in. `setup.sh` limits them to Tailscale if it is the one that turns Remote Login on.
- Commands you save in the app are not in the phone's backups, so they don't move to a new phone.
- With **Share automatically** on, everything you copy on the phone goes to that computer the next time its screen is open, passwords included. In the other direction the app skips what a Mac's password manager marks as private, but not every program marks it, and Windows and Linux don't say. It's off until you turn it on for a computer.
- A terminal that keeps running stays open on the computer, logged in as you, until you end it or restart the computer. Its socket and settings are in `~/.pluggedin`, which only your account and administrators can open. Turn off **Keep running** in the terminal's menu if you don't want this.
- A notification shows the name of the computer and of the program on the lock screen, never the command's arguments or output.
