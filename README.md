# Plugged In

An iPhone app for reaching your own computers: a terminal, the screen, files and everyday controls for Mac, Windows and Linux.

Everything travels through one SSH connection inside your [Tailscale](https://tailscale.com) network. There is no Plugged In server and nothing of ours to install on the computers.

> **Early development.** The app has been tested in the simulator, but not yet with many real computers. Expect rough edges.

## Build it

You need Xcode 26.5 or later and an iPhone or simulator with iOS 26.

1. Open `PluggedIn.xcodeproj` and run the `PluggedIn` scheme in a simulator.
2. To run on your iPhone, copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and fill in your team and a bundle identifier.

Turn on the `-demo` launch argument in the scheme to start with sample computers that need no network.

## How it fits together

| Package | Job |
| --- | --- |
| `PluggedInCore` | Shared types, the interfaces between packages, and fakes for tests and previews |
| `DesignSystem` | Colors, type and shared controls |
| `SecureStore` | Device key, passwords, pinned computer identities, Face ID |
| `SSHTransport` | Connections, commands, shells, tunnels and file transfer |
| `TerminalFeature` | The terminal |
| `ScreenFeature` | Seeing and controlling the screen, and the VNC engine |
| `RDPEngine` | The RDP engine |
| `ManageFeature` | Health, processes, files and power |

Start with [the architecture](docs/architecture.md). [The design](docs/design.md) describes how every screen looks. [CONTRIBUTING.md](CONTRIBUTING.md) covers tests and pull requests.

## License

[MIT](LICENSE). The app shows the licenses of the libraries it uses under "Licenses" on Home.
