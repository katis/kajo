#if canImport(Glibc)
// Digest on Linux (docs/modules/linux.md): SHA-256 written in Swift
// (SHA256.swift), the same bytes as CommonCrypto's `CC_SHA256`, which a Mac
// test compares on a thousand seeded inputs.

enum Digest {
    /// SHA-256 of `bytes` (32 bytes).
    static func sha256(_ bytes: [UInt8]) -> [UInt8] { SHA256.hash(bytes) }
}
#endif
