# Pairing through iCloud Keychain

The Mac app and the iPhone app find each other through the owner's iCloud Keychain, which is encrypted end to end. It replaces the QR code and the password on a Mac. Windows and Linux use [the pairing code](pairing-code.md).

## Steps

1. The Mac app writes an entry with the Mac's address and host key fingerprints.
2. The iPhone shows the Mac as found. Nothing else happens until the owner taps "Add".
3. The iPhone writes a request with its public key, and shows a check code made from that key.
4. The Mac app opens its window with the same check code. The owner clicks "Allow" and confirms with Touch ID or the password.
5. The Mac app adds the key to `~/.ssh/authorized_keys` and writes its answer into the Mac's entry.
6. The iPhone connects, compares the Mac's host key with the fingerprints from the entry, logs in with its key, and only then pins the fingerprints and adds the Mac.
7. The iPhone deletes its request.

iCloud Keychain doesn't tell apps when something arrives, so both look every few seconds while they need to.

## Entries

Both are generic passwords in the access group `TEAM.APP_BUNDLE_IDENTIFIER.shared`, marked as synchronizable. Only apps from the same team can read them. Each device writes only its own entry, so two devices never overwrite each other.

| Service | Account | Written by |
| --- | --- | --- |
| `shared-computers` | The Mac's ID, a UUID the Mac app makes once | The Mac |
| `pairing-requests` | The fingerprint of the iPhone's key | The iPhone |

A Mac's entry is JSON:

| Field | Value |
| --- | --- |
| `version` | `1` |
| `code` | A [pairing code](pairing-code.md) |
| `machine` | The picture to show, such as `macbook`. Can be missing |
| `answers` | `allowed` or `declined` for each request ID that is still there |

A request is JSON too:

| Field | Value |
| --- | --- |
| `version` | `1` |
| `id` | A new UUID for every attempt |
| `computer` | The ID of the Mac it asks |
| `deviceName` | "iPhone", because iOS doesn't give apps the real name |
| `key` | The public key in X9.63 form, as base64 |

Apps leave out entries they can't read, such as those from a newer version. No entry holds a password or a private key.

## Changes later

- **A new address, port, screen sharing port or network card** reaches the iPhone by itself. It replaces only what changed on the Mac, so the owner's own edits stay. This also works for a Mac that was in the list before it was paired through iCloud.
- **On battery power** a Mac may stop offering to be woken. The iPhone remembers which computer wakes it until the Mac offers it again.
- **A new host key** doesn't. The app refuses to connect until the owner pairs again.
- **"Remove" on the Mac** deletes the line the Mac app added for that iPhone. Any other line with the same key stays, such as one from a QR code or one with options like `restrict`, and the app says so.
- **Turning off "Show this Mac on your iPhones"** deletes the Mac's entry. iPhones that are already allowed keep working.
- **Deleting a Mac on the iPhone** leaves its key on the Mac. The iPhone can add it again without a new question, until it is removed on the Mac.

## Limits

- The system doesn't say whether iCloud Keychain is on. If it is off, everything seems to work but the entries never leave the device.
- The Mac app turns nothing on by itself. It opens the settings for Remote Login and Screen Sharing.
- Screen Sharing has a login of its own, which the key doesn't replace.
