enum PastedText {
    /// The bytes to send for a paste. Control characters could end a marked paste early or press keys, so they
    /// become spaces.
    static func bytes(_ text: String, isBracketed: Bool) -> [UInt8] {
        let lines = text.replacing("\r\n", with: "\r").replacing("\n", with: "\r")
        let safe = lines.unicodeScalars.map { scalar -> Unicode.Scalar in
            scalar.properties.generalCategory == .control && scalar != "\r" && scalar != "\t" ? " " : scalar
        }
        let bytes = Array(String(String.UnicodeScalarView(safe)).utf8)
        return isBracketed ? Array("\u{1b}[200~".utf8) + bytes + Array("\u{1b}[201~".utf8) : bytes
    }
}
