#if canImport(Glibc)
import Glibc

// Native loading on Linux (docs/modules/linux.md): `dlopen` and `dlsym` as
// on Darwin. A native module linked into the main executable is an Apple
// product path (AOT 2's section `__DATA_CONST,__kajo_native`), so the main
// image has no such section here.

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
            unsafe h = UnsafeMutableRawPointer(bitPattern: 0)
        } else {
            guard let o = unsafe dlopen(name, RTLD_NOW | RTLD_LOCAL) else {
                return unsafe .failure(.cannotOpen(dlerror().map { unsafe String(cString: $0) } ?? name))
            }
            unsafe h = o
        }
        guard let d = unsafe dlsym(h, symbol) else { return unsafe .failure(.noSymbol) }
        return unsafe .success(UnsafeRawPointer(d))
    }

    /// The address of `symbol` in the main executable, nil when it exports
    /// none (`dlopen(NULL)` is the main program).
    static func mainImageSymbol(_ symbol: String) -> UnsafeRawPointer? {
        guard let h = unsafe dlopen(nil, RTLD_NOW) else { return nil }
        return unsafe UnsafeRawPointer(dlsym(h, symbol))
    }

    /// The main executable's section `segment,section`: none on Linux.
    static func mainImageSection(_ segment: String, _ section: String) -> (UnsafeRawPointer, UInt)? { nil }
}
#endif
