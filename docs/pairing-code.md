# Pairing code

A setup script shows this address as a QR code. `PairingCode` in `PluggedInCore` reads it.

```
pluggedin://pair?v=1&name=Office%20PC&addr=office.example.ts.net&user=ana&os=windows&screen=rdp:3389&fp=SHA256%3A47DEQpj8HBSa%2B%2FTImW%2B5JCeuQeRkm5NMpJWZG3hSuFU
```

| Field | Required | Value |
| --- | --- | --- |
| `v` | Yes | `1` |
| `name` | Yes | The name to show, up to 128 characters |
| `addr` | Yes | Host name, IPv4 address, or IPv6 address without brackets |
| `user` | Yes | The account to log in to |
| `os` | Yes | `macos`, `windows` or `linux` |
| `fp` | Yes, can repeat | A host key fingerprint as `ssh-keygen -lf` prints it, starting with `SHA256:` |
| `port` | No | SSH port. `22` if left out |
| `screen` | No | `vnc:PORT` or `rdp:PORT`. Leave it out when screen sharing is off |
| `mac` | No | The network card's MAC address, for waking the computer |

- Percent-encode every value. Fingerprints contain `+` and `/`.
- Only `fp` can repeat. The app rejects a code that repeats another field, or has an invalid value.
- The code contains no secret. It proves which computer is the right one, so it must reach the phone's camera directly from that computer's screen.
- The app reads codes only with its own scanner. It doesn't register the `pluggedin` scheme, so a link on a web page can't start pairing.
