// The core's foundations (docs/modules/foundations.md): rules kept by a
// test that reads the sources ("A rule every member of a type must keep is
// kept by a test that reads the source", AGENTS.md).
//
// 1. Every call the core makes to the operating system goes through
//    `Sources/KajoVM/Platform/`: no other file imports Darwin, MachO,
//    CommonCrypto or Glibc, qualifies a name with `Darwin.`, declares a C
//    function by `@_silgen_name`, or names a call or a type of the
//    inventory's list below. Foundation and Dispatch are imported only by
//    the files of `foundationFiles`, each with what it uses of them.
// 2. One file names `assumingMemoryBound(to: Atomic<` (the heap words'
//    accessors and their rule, `ObjectMemory/HeapAtomics.swift`). Binding
//    freshly allocated memory with `bindMemory(to: Atomic<...>)` (the side
//    tables, five sites) makes atomics of memory nothing else uses as plain
//    integers, and is not what the rule is about.
//
// It is a text rule, not a type check: Foundation re-exports Darwin, so a
// file that imports Foundation can call Darwin by a name that is not on the
// list (the list is every OS name the core used at f16e09c that the core
// does not also declare; the compiler, not this test, keeps the files
// without Foundation clean: they cannot see Darwin at all).

import Foundation
import Synchronization
import Testing

private let kajoVMRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/KajoVM").path

/// The files outside Platform/ that import Foundation or Dispatch, with
/// what they use of it (a port must find each on its system or replace
/// it; open question 4 of the brief).
let foundationFiles: [String: String] = [
    "Headless.swift": "Foundation: String(format:), FileManager and Data (the run line's files)",
    "Loader/FuzzEntry.swift": "Foundation: FileManager, Data, Date, ObjCBool (the fuzz driver's corpus)",
    "ObjectMemory/Snapshot.swift": "Foundation: Data and URL (an image's file read and written whole)",
    "Processes/External.swift": "Dispatch: DispatchQueue and DispatchTime (the Delay timers)",
    "Processes/SavedProcesses.swift": "Foundation: Data and URL (a saved image's file)",
    "Shell/CloseWait.swift": "Foundation: FileHandle and Data (the close trace on standard error)",
    "Shell/Shell.swift": "Foundation: NSLock, FileManager, FileHandle, Data, ProcessInfo (the host surface)",
    "Shell/TranscriptLine.swift": "Foundation: JSONSerialization and Data (a transcript line's JSON)",
]

/// OS names the core used at f16e09c (the inventory's names, foundations
/// part 1) that the core does not declare itself: a call of one, or the
/// type, outside Platform/ fails.
let platformOnlyNames: Set<String> = [
    "pthread_mutex_lock", "pthread_mutex_unlock", "pthread_mutex_trylock", "pthread_mutex_init", "pthread_mutex_destroy",
    "pthread_cond_wait", "pthread_cond_signal", "pthread_cond_broadcast", "pthread_cond_init", "pthread_cond_destroy",
    "pthread_cond_timedwait_relative_np", "pthread_create", "pthread_join", "pthread_self", "pthread_main_np",
    "pthread_mach_thread_np", "pthread_from_mach_thread_np", "pthread_threadid_np", "pthread_attr_init",
    "pthread_attr_destroy", "pthread_attr_set_qos_class_np", "pthread_set_qos_class_self_np",
    "pthread_override_qos_class_start_np", "pthread_override_qos_class_end_np", "qos_class_self",
    "os_unfair_lock_lock", "os_unfair_lock_unlock", "clock_gettime_nsec_np", "mach_absolute_time", "mach_timebase_info",
    "usleep", "sched_yield", "thread_info", "proc_pidinfo", "getpid", "mmap", "munmap", "madvise", "vm_map",
    "mach_make_memory_entry_64", "mach_port_deallocate", "mach_task_self_", "memset", "memcpy", "memmove", "memcmp",
    "realloc", "dlopen", "dlsym", "dlerror", "getsectiondata", "_dyld_get_image_header", "CC_SHA256", "lstat",
    "unlink", "realpath", "mkdirat", "arc4random_buf", "errno", "getenv", "atexit", "fopen", "fputs", "fclose",
    // types and constants
    "pthread_mutex_t", "pthread_cond_t", "pthread_t", "pthread_attr_t", "pthread_override_t", "qos_class_t",
    "os_unfair_lock", "os_unfair_lock_t", "mach_port_t", "mach_timebase_info_data_t", "timespec",
    "thread_extended_info", "thread_identifier_info", "integer_t", "kern_return_t", "mach_msg_type_number_t",
    "thread_flavor_t", "vm_address_t", "vm_size_t", "memory_object_size_t", "mach_header_64",
    "CLOCK_UPTIME_RAW", "CLOCK_THREAD_CPUTIME_ID", "CLOCK_REALTIME", "QOS_CLASS_USER_INITIATED", "QOS_CLASS_UTILITY",
    "QOS_CLASS_UNSPECIFIED", "KERN_SUCCESS", "THREAD_EXTENDED_INFO", "THREAD_IDENTIFIER_INFO", "PROT_READ",
    "PROT_WRITE", "MAP_ANON", "MAP_PRIVATE", "MAP_FAILED", "MADV_FREE", "VM_PROT_READ", "VM_PROT_WRITE",
    "VM_FLAGS_FIXED", "VM_FLAGS_OVERWRITE", "VM_INHERIT_NONE", "MAP_MEM_NAMED_CREATE", "MACH_PORT_NULL",
    "O_RDONLY", "O_WRONLY", "O_CREAT", "O_EXCL", "O_NOFOLLOW", "O_DIRECTORY", "S_IFMT", "S_IFLNK", "EEXIST", "EINTR",
    "RTLD_NOW", "RTLD_LOCAL", "CC_SHA256_DIGEST_LENGTH", "CC_LONG",
]

/// One line's findings for rule 1 (comments and string literals removed
/// first).
func platformRuleFindings(_ text: String, foundationAllowed: Bool) -> [String] {
    var out: [String] = []
    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = codeOnly(String(raw))
        let t = line.trimmingCharacters(in: .whitespaces)
        if let m = t.wholeMatch(of: /import\s+(\w+)/) {
            let mod = String(m.output.1)
            if ["Darwin", "MachO", "CommonCrypto", "Glibc", "Musl", "WinSDK", "ucrt"].contains(mod)
                || (["Foundation", "Dispatch", "FoundationEssentials"].contains(mod) && !foundationAllowed) {
                out.append("import \(mod)")
            }
            continue
        }
        if line.contains("Darwin.") { out.append("Darwin.: \(t)") }
        if line.contains("@_silgen_name") { out.append("@_silgen_name: \(t)") }
        for name in topLevelIdentifiers(line) where platformOnlyNames.contains(name) { out.append("\(name): \(t)") }
    }
    return out
}

/// The identifiers of a line that are not after a `.` (a member's name
/// is not an OS call).
private func topLevelIdentifiers(_ line: String) -> [String] {
    var out: [String] = [], cur = "", prev: Character = " "
    func isIdent(_ c: Character) -> Bool { c == "_" || c.isLetter || c.isNumber }
    var start: Character = " "
    for c in line {
        if isIdent(c) {
            if cur.isEmpty { start = prev }
            cur.append(c)
        } else {
            if !cur.isEmpty && start != "." && !(cur.first!.isNumber) { out.append(cur) }
            cur = ""
        }
        prev = c
    }
    if !cur.isEmpty && start != "." && !(cur.first!.isNumber) { out.append(cur) }
    return out
}

/// The line without its `//` comment and with string literals emptied.
private func codeOnly(_ line: String) -> String {
    var out = "", inString = false, escaped = false
    let it = Array(line)
    var i = 0
    while i < it.count {
        let c = it[i]
        if inString {
            if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false; out.append(c) }
        } else if c == "\"" { inString = true; out.append(c) }
        else if c == "/" && i + 1 < it.count && it[i + 1] == "/" { break }
        else { out.append(c) }
        i += 1
    }
    return out
}

private func coreFiles() throws -> [String] {
    let fm = FileManager.default
    guard let e = fm.enumerator(atPath: kajoVMRoot) else { return [] }
    return e.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }.sorted()
}

@Suite struct PlatformRuleTests {
    /// Rule 1 over every file of Sources/KajoVM outside Platform/.
    @Test func noOperatingSystemCallOutsideThePlatformModule() throws {
        var found: [String] = [], files = 0, platform = 0
        var foundationSeen: Set<String> = []
        for rel in try coreFiles() {
            if rel.hasPrefix("Platform/") { platform += 1; continue }
            files += 1
            let text = try String(contentsOfFile: kajoVMRoot + "/" + rel, encoding: .utf8)
            if text.split(separator: "\n").contains(where: { $0 == "import Foundation" || $0 == "import Dispatch" }) {
                foundationSeen.insert(rel)
            }
            found += platformRuleFindings(text, foundationAllowed: foundationFiles[rel] != nil).map { "\(rel): \($0)" }
        }
        #expect(files > 100 && platform >= 10, "the scan read \(files) files and \(platform) under Platform/")
        for f in found { Issue.record("\(f): an operating-system name outside Sources/KajoVM/Platform/") }
        for f in foundationFiles.keys.sorted() where !foundationSeen.contains(f) {
            Issue.record("\(f): listed in foundationFiles but imports neither Foundation nor Dispatch")
        }
        print("platform-rule files=\(files) platform=\(platform) findings=\(found.count) foundation=\(foundationSeen.count)")
    }

    /// Rule 2: one file binds raw memory to `Atomic`.
    @Test func oneFileBindsHeapWordsToAtomic() throws {
        var files: [String] = []
        for rel in try coreFiles() {
            let text = try String(contentsOfFile: kajoVMRoot + "/" + rel, encoding: .utf8)
            let code = text.split(separator: "\n").map { codeOnly(String($0)) }.joined(separator: "\n")
            if code.contains("assumingMemoryBound(to: Atomic<") { files.append(rel) }
        }
        #expect(files == ["ObjectMemory/HeapAtomics.swift"], "files that bind raw memory to Atomic: \(files)")
    }

    /// The facts the heap words' rule leans on: an `Atomic` has the size,
    /// stride and alignment of the integer it holds.
    @Test func anAtomicIsLaidOutAsItsInteger() {
        #expect(MemoryLayout<Atomic<UInt64>>.size == MemoryLayout<UInt64>.size)
        #expect(MemoryLayout<Atomic<UInt64>>.stride == MemoryLayout<UInt64>.stride)
        #expect(MemoryLayout<Atomic<UInt64>>.alignment == MemoryLayout<UInt64>.alignment)
        #expect(MemoryLayout<Atomic<UInt8>>.size == 1 && MemoryLayout<Atomic<UInt8>>.stride == 1)
        #expect(MemoryLayout<Atomic<UInt8>>.alignment == 1)
    }

    /// The scan itself: planted violations are found; the platform
    /// module's own names, a method of an OS name and a comment are not.
    @Test func thePlantedViolationsAreFound() {
        let planted = """
            import Darwin
            import Foundation
            import Synchronization
                unsafe pthread_mutex_lock(m)
                let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                unsafe Darwin.free(p)
            @_silgen_name("proc_pidinfo")
                let m: UnsafeMutablePointer<pthread_mutex_t>
                unsafe vm.pointee.schedLock.lock()
                let t1 = Clock.uptimeNs()
                Sleep.yield()
                s.read(into: &b)
                // usleep(10) in a comment
                print("memcpy in a string")
            """
        let found = platformRuleFindings(planted, foundationAllowed: false)
        #expect(found == [
            "import Darwin", "import Foundation",
            "pthread_mutex_lock: unsafe pthread_mutex_lock(m)",
            "clock_gettime_nsec_np: let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)",
            "CLOCK_UPTIME_RAW: let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)",
            "Darwin.: unsafe Darwin.free(p)",
            "@_silgen_name: @_silgen_name(\"\")",
            "pthread_mutex_t: let m: UnsafeMutablePointer<pthread_mutex_t>",
        ], "\(found)")
        #expect(platformRuleFindings("import Foundation\n", foundationAllowed: true).isEmpty)
    }
}
