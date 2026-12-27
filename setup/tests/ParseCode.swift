// Reads pairing codes, one per line, with the app's own parser.

@main
enum ParseCode {
    static func main() throws {
        while let line = readLine() {
            let code = try PairingCode(scanned: line)
            print(code.host.platform, code.host.name, code.host.address, code.fingerprints.count)
        }
    }
}
