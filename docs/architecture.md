# Architecture

The app is one Xcode project and a local Swift package per module. A package may depend on `PluggedInCore` and, if it has screens, on `DesignSystem`, but on no other package of ours. The app target is the only place that knows them all.

```
                 PluggedIn (app)
                       |
  TerminalFeature  ScreenFeature  ManageFeature
  SecureStore      SSHTransport   RDPEngine
                       |
                 PluggedInCore
```

`AppDependencies` picks the implementation behind each interface. To replace a part, conform to its protocol in `PluggedInCore` and change that one file.

## Interfaces

| Protocol | Implemented by | Used by |
| --- | --- | --- |
| `HostRepository` | `PluggedInCore` | App |
| `HostTrustStore` | `SecureStore` | `SSHTransport`, app |
| `CredentialStore` | `SecureStore` | `SSHTransport`, `ScreenFeature`, app |
| `OwnerAuthenticating` | `SecureStore` | `ScreenFeature`, app |
| `HostConnecting`, `HostSession` | `SSHTransport` | Every feature |
| `HostPairing` | `SSHTransport` | App |
| `HostReachabilityChecking` | `ManageFeature` | App |
| `ScreenEngine`, `ScreenEngineProviding` | `ScreenFeature` (VNC), `RDPEngine` (RDP) | `ScreenFeature` |

Features receive a `SessionPool` as their `HostConnecting`. It hands all of them the same session for a computer, so a feature closes the channels it opened but never the session.

Each interface has a fake in `PluggedInCore/Fakes`. Fakes are compiled only in debug builds.

## Security rules

These hold for every change:

- **Check the computer before showing it anything.** `HostTrustStore.verify` throws for an unknown or changed key. A connection must call it before it offers a key or password, and there is no option to continue anyway.
- **Pin only during pairing**, after a pairing code or the owner confirmed the fingerprint and a login with the new key worked.
- **Keep the device key in the Secure Enclave.** `DeviceSigningKey` has no other kind in release builds.
- **Wrap passwords in `Secret`.** It hides its content from logs and can't be encoded to a file.
- **Never build a command from text.** Use `RemoteCommand.program` with separate arguments. In a script, insert values through `ShellQuoting`. Send passwords through standard input.
- **Treat names and paths from a computer as hostile.** `RemotePath.appending` rejects a name that would lead outside its folder.
- **Type a saved password only on a lock screen.** `ScreenUnlocker` asks for the owner every time, then checks the computer's lock and its account over SSH right before it types. If it can't tell, it types nothing.
- **Fail closed.** A part that isn't finished throws `NotAvailableError` or refuses. It never pretends to succeed.

## Commands on Windows

OpenSSH on Windows passes a command to whichever shell the computer is set to use. `CommandLineEncoder` sends PowerShell a base64 script, which every shell passes along unchanged. Windows PowerShell 5.1 alters a few arguments when it starts a program: empty ones, ones with a double quote, and ones with a space that end in a backslash. The encoder refuses those.

## SSH host keys

The SSH library supports Ed25519 and ECDSA host keys, not RSA. Setup scripts should put the fingerprints of those two in the pairing code.
