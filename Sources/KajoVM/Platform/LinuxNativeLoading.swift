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
