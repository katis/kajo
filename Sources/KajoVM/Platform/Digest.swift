#if canImport(Darwin)
import CommonCrypto
// Digest (docs/modules/foundations.md): SHA-256, for the native layout's
// and the bound module's content hashes (CommonCrypto on Darwin; any
// SHA-256 elsewhere gives the same bytes).

enum Digest {
    /// SHA-256 of `bytes` (32 bytes).
    static func sha256(_ bytes: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        bytes.withUnsafeBufferPointer { b in
            out.withUnsafeMutableBufferPointer { o in
                _ = unsafe CC_SHA256(b.baseAddress, CC_LONG(b.count), o.baseAddress)
            }
        }
        return out
    }
}
#endif // canImport(Darwin)
