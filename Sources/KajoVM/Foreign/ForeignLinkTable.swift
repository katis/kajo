// Calling C from apps, part 3 (docs/modules/ffi-apps.md): the table of C
// functions a Release app's build made from its image (`kajo foreign-table`,
// written by the lowering's object writer, `lower/src/foreign.rs`) and the
// link bound. The host reads it out of its own binary and hands it to the VM
// as `ForeignConfig.libraries`; the VM reads no section.

@safe public enum ForeignLinkTable {
    /// One entry: the function's address, then its names' (the library's
    /// file and the function, each ended by a 0).
    static let entryBytes = 16

    /// The table linked into the process's main executable: each library's
    /// functions and their addresses. nil when the executable has none (a
    /// Debug build, a project whose KAJO_FOREIGN is NO).
    public static func linkedInMainImage() -> [String: [String: UInt]]? {
        guard let section = unsafe NativeLoading.mainImageSection("__DATA_CONST", "__kajo_ffi") else { return nil }
        return unsafe read(section.0, bytes: Int(section.1))
    }

    /// The entries in the `bytes` bytes at `table`, in any order.
    static func read(_ table: UnsafeRawPointer, bytes: Int) -> [String: [String: UInt]] {
        var out: [String: [String: UInt]] = [:]
        for i in 0..<bytes / entryBytes {
            let e = unsafe table + i * entryBytes
            guard let names = unsafe e.load(fromByteOffset: 8, as: UnsafePointer<UInt8>?.self) else { continue }
            let library = unsafe text(names)
            let function = unsafe text(names + library.count + 1)
            out[String(decoding: library, as: UTF8.self), default: [:]][String(decoding: function, as: UTF8.self)] = unsafe e.load(as: UInt.self)
        }
        return out
    }

    private static func text(_ at: UnsafePointer<UInt8>) -> [UInt8] {
        var out: [UInt8] = []
        while unsafe at[out.count] != 0 { out.append(unsafe at[out.count]) }
        return out
    }
}
