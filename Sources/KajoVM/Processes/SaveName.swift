// Where an image may be saved (docs/modules/image-save-path.md): the one
// rule for the name a program in the image gives its save. The image gives
// at most a file name, never a folder: the host owns the folder (its
// `ImageFolder`) and the write. Primitive 142 checks a name here before
// anything is saved, and every host that takes a name checks it here too;
// a second copy of the rule is a finding.

/// The rule for a save's name.
public enum ImageSaveName {
    /// The longest name, in bytes (one path component on the systems Kajo
    /// runs on).
    public static let maxBytes = 255

    /// Why `bytes` is not a save's name, or nil when it is one: one path
    /// component of valid UTF-8, 1 to 255 bytes, with no `/` and no NUL,
    /// not `.` or `..`, not starting with `.`.
    public static func refusal(_ bytes: [UInt8]) -> String? {
        if bytes.isEmpty { return "the name is empty" }
        if bytes.count > maxBytes { return "the name is longer than \(maxBytes) bytes" }
        if bytes.contains(0) { return "the name holds a NUL" }
        if bytes.contains(0x2F) { return "the name holds a /: an image gives a file name, never a folder" }
        if String(validating: bytes, as: UTF8.self) == nil { return "the name is not valid UTF-8" }
        if bytes == [0x2E] || bytes == [0x2E, 0x2E] { return "the name is . or .." }
        if bytes.first == 0x2E { return "the name starts with ." }
        return nil
    }

    /// The same for a Swift String (its UTF-8 bytes).
    public static func refusal(_ name: String) -> String? { refusal(Array(name.utf8)) }
}
