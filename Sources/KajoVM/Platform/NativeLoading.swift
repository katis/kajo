#if canImport(Darwin)
import Darwin
import MachO
// Native loading (docs/modules/foundations.md): opening a compiled
// module's library and finding a symbol in it, and the section of the main
// executable a linked-in module is found by (AOT 1 and 2).

enum NativeLoading {
    /// Open the library at `path` for the process's life and answer the
    /// address of `symbol` in it, or why not.
    static func open(_ path: String, symbol: String) -> Result<UnsafeRawPointer, NativeLoadFailure> {
        guard let h = unsafe dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            return unsafe .failure(.cannotOpen(dlerror().map { unsafe String(cString: $0) } ?? path))
        }
        guard let d = unsafe dlsym(h, symbol) else { return unsafe .failure(.noSymbol) }
        return unsafe .success(UnsafeRawPointer(d))
    }

    /// The contents of section `segment,section` of the process's main
    /// executable and its size in bytes, nil when it has none.
    static func mainImageSection(_ segment: String, _ section: String) -> (UnsafeRawPointer, UInt)? {
        guard let mh = unsafe _dyld_get_image_header(0) else { return nil }
        var size: UInt = 0
        let header = unsafe UnsafeRawPointer(mh).assumingMemoryBound(to: mach_header_64.self)
        guard let p = unsafe getsectiondata(header, segment, section, &size) else { return nil }
        return (UnsafeRawPointer(p), size)
    }
}
#endif // canImport(Darwin)
enum NativeLoadFailure: Error {
    /// The library would not open: the loader's message.
    case cannotOpen(String)
    /// It opened and has no such symbol.
    case noSymbol
}
