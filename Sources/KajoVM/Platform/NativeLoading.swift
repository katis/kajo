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

    /// Calling C, part 1 (docs/modules/ffi-call.md): the address of
    /// `symbol` in the library `name` (opened for the process's life, by
    /// the system's loader and its search rules), or in every image the
    /// process has loaded when `name` is empty; or why not, in the loader's
    /// words.
    static func librarySymbol(_ name: String, _ symbol: String) -> Result<UnsafeRawPointer, NativeLoadFailure> {
        let h: UnsafeMutableRawPointer?
        if name.isEmpty {
            unsafe h = UnsafeMutableRawPointer(bitPattern: -2)
        } else {
            guard let o = unsafe dlopen(name, RTLD_NOW | RTLD_LOCAL) else {
                return unsafe .failure(.cannotOpen(dlerror().map { unsafe String(cString: $0) } ?? name))
            }
            unsafe h = o
        }
        guard let d = unsafe dlsym(h, symbol) else { return unsafe .failure(.noSymbol) }
        return unsafe .success(UnsafeRawPointer(d))
    }

    /// The address of `symbol` in the process's main executable, nil when
    /// it exports none (the Release module's part 4: the lowering linked
    /// into the distributed `kajo`).
    static func mainImageSymbol(_ symbol: String) -> UnsafeRawPointer? {
        // RTLD_MAIN_ONLY: the main executable alone.
        unsafe UnsafeRawPointer(dlsym(UnsafeMutableRawPointer(bitPattern: -5), symbol))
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
