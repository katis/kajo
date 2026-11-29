#if os(Linux)
// `kajo new` on Linux (docs/modules/linux.md): the project's files are
// written as on the Mac; the Xcode project is not made (xcodegen and Xcode
// are the Mac's), and the command says how to make it later.

extension AppProjectGenerator {
    /// Never makes the Xcode project on Linux: false, as when the Mac has no
    /// xcodegen.
    public static func generateXcodeProject(in directory: String, xcodegen: String? = nil) throws -> Bool { false }
}
#endif
