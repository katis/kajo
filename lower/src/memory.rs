// The lowering's second front (docs/modules/native-tier-compile.md, part
// 2a): the facts lowered into memory of this process instead of into an
// object file, through cranelift-jit with a memory provider of the
// module's own. The same `lower_all` writes both; only the target differs
// (`target_for`, not position independent, which cranelift-jit asks for on
// arm64), so the code is the object file's code but for the addressing of
// its tables (part 1, item 1: instructions equal to four digits).
//
// The region. One mapping of the process, reserved at the first compile
// (never at start; a process that never compiles maps nothing), never
// moved: code in its first half, data in its second, so an `adrp` in the
// code reaches every table it reads (part 1's first pass lost 18 launches
// of 96 to a second mapping placed elsewhere). On macOS it is mapped for
// JIT use (`MAP_JIT`), which a hardened process without the `allow-jit`
// entitlement refuses: the refusal is a cause, not a panic. On Linux it is
// plain read-write-execute memory.
//
// Its halves are blocks of `BLOCK` bytes. A compile takes runs of at least
// `RUN_BLOCKS` blocks from each half under the region's lock and fills
// them (its arena; since part 3a of docs/modules/native-tier-compile.md a
// run is what an allocation needs rounded up to a block, where it was at
// least four blocks: the compile thread's units under `--jit hot` hold a
// few methods each, and 256 KiB a half a unit spent 2048 units' worth of a
// 512 MiB half); a compile's end gives back nothing, and the arena goes
// back whole when its owner calls `kajo_lower_memory_release`, which the
// VM does at its end, after its workers were joined. This is the one free
// of the part: no span of an arena is given back alone and nothing is
// freed while workers run (part 2b's allocator).
//
// Write access. On macOS write access to memory mapped for JIT use is per
// thread: the compiling thread takes it (`pthread_jit_write_protect_np(0)`)
// right before the lowering writes the first function and gives it back
// right after cranelift-jit's relocations, two toggles a compile, in
// `Writing` below; no other thread ever writes code, and the workers that
// run code from the same region keep execute access throughout. Then the
// instruction cache of every code range written is cleaned
// (`sys_icache_invalidate`, `__clear_cache` on Linux) before the
// descriptor is handed out. The workers that run the code are started
// after the compile; that their pipelines see the new code rests on the
// clean and on thread creation, and no test on this machine can fail on
// it (an Apple core keeps no stale instruction for memory it never ran).
//
// A full region. Since part 2c, step 0 (docs/modules/native-tier-compile.md)
// `allocate` answers it as an error, cranelift-jit's `define_function` and
// `define_data` hand the error back, and `lower_all` ends the compile there
// (an allocation is the batch's failure, `Fail::Batch`): nothing is
// finalized, and the compile answers the cause `full` with everything it
// took given back. Part 2a handed out heap memory nobody ran for the rest
// of the compile, because `lower_all` unwrapped the error.

use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::Instant;

use cranelift_jit::{BranchProtection, JITBuilder, JITMemoryKind, JITMemoryProvider, JITModule};
use cranelift_module::{default_libcall_names, ModuleResult};

use crate::{lower_all, read_facts, say, target_for};

/// A block of either half.
pub const BLOCK: usize = 64 << 10;
/// The fewest blocks a run takes: one (64 KiB), so an arena is what its
/// compile needs, rounded up to a block (part 3a; it was four).
pub const RUN_BLOCKS: usize = 1;
/// The process's region by default: 1 GiB of address space, 512 MiB a
/// half, touched only where code and data are written.
pub const DEFAULT_REGION_BYTES: usize = 1 << 30;
/// The largest region (`kajo_lower_region_new`): every table in reach of
/// every function with room to spare (an `adrp` reaches 4 GiB; cranelift-jit
/// asserts 2).
pub const MAX_REGION_BYTES: usize = 2 << 30;
/// The smallest: one run a half.
pub const MIN_REGION_BYTES: usize = 2 * RUN_BLOCKS * BLOCK;

const CODE: usize = 0;
const DATA: usize = 1;

/// Why a compile into memory gave no code (`KajoMemoryReport.cause`).
pub const CAUSE_NONE: u64 = 0;
/// The system refused the mapping (a hardened process without the
/// `allow-jit` entitlement), or the test seam did.
pub const CAUSE_REFUSED: u64 = 1;
/// The region has no run left for this compile.
pub const CAUSE_FULL: u64 = 2;
/// The facts were refused (their version, a line that does not parse).
pub const CAUSE_FACTS: u64 = 3;
/// The lowering failed (a panic, caught; a relocation out of reach).
pub const CAUSE_LOWERING: u64 = 4;

/// One region of code memory.
pub struct Region {
    bytes: usize,
    /// The test seam: the mapping is refused as the system refuses it.
    refuse: bool,
    /// The broken variant of the reach test (by hand,
    /// `KAJO_LOWER_BROKEN_DATA_APART=1` in the lowering's unit tests): the
    /// data in a mapping of its own, placed far from the code.
    data_apart: bool,
    st: Mutex<State>,
}

#[derive(Default)]
struct State {
    /// The halves' first bytes; 0 until reserved.
    base: [usize; 2],
    /// Which blocks of each half are taken.
    taken: [Vec<bool>; 2],
    /// The blocks of each half taken now and at most.
    in_use: [usize; 2],
    high: [usize; 2],
    /// Arenas not yet given back, compiles made, arenas given back, and the
    /// compiles refused for each cause.
    live: u64,
    compiles: u64,
    given_back: u64,
    refused: u64,
    full: u64,
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> { m.lock().unwrap_or_else(|e| e.into_inner()) }

#[cfg(target_os = "macos")]
const MAP_FLAGS: libc::c_int = libc::MAP_PRIVATE | libc::MAP_ANON | libc::MAP_JIT;
#[cfg(not(target_os = "macos"))]
const MAP_FLAGS: libc::c_int = libc::MAP_PRIVATE | libc::MAP_ANONYMOUS;

/// Part 2c, step 0d (docs/modules/native-tier-compile.md): what a refused
/// mapping most likely means, said after the system's own error.
#[cfg(target_os = "macos")]
const LIKELY_REFUSAL: &str = " (likely a hardened process signed without the com.apple.security.cs.allow-jit entitlement, which \
    refuses memory mapped for JIT use)";
#[cfg(not(target_os = "macos"))]
const LIKELY_REFUSAL: &str = "";

fn map(bytes: usize, hint: usize) -> Result<usize, String> {
    let prot = libc::PROT_READ | libc::PROT_WRITE | libc::PROT_EXEC;
    let p = unsafe { libc::mmap(hint as *mut libc::c_void, bytes, prot, MAP_FLAGS, -1, 0) };
    if p == libc::MAP_FAILED {
        return Err(format!("{}", std::io::Error::last_os_error()));
    }
    Ok(p as usize)
}

impl Region {
    /// A region of `bytes` (rounded down to whole runs, at least
    /// `MIN_REGION_BYTES`, at most `MAX_REGION_BYTES`); nothing is mapped
    /// until its first compile.
    pub fn new(bytes: usize, refuse: bool) -> Result<Region, String> {
        if bytes < MIN_REGION_BYTES || bytes > MAX_REGION_BYTES {
            return Err(format!("a region is {MIN_REGION_BYTES} to {MAX_REGION_BYTES} bytes, not {bytes}"));
        }
        let bytes = bytes / (2 * BLOCK) * (2 * BLOCK);
        let data_apart = std::env::var("KAJO_LOWER_BROKEN_DATA_APART").map(|v| v == "1").unwrap_or(false);
        Ok(Region { bytes, refuse, data_apart, st: Mutex::new(State::default()) })
    }

    /// The process's own region, `DEFAULT_REGION_BYTES`.
    pub fn process() -> &'static Region {
        static R: OnceLock<Region> = OnceLock::new();
        R.get_or_init(|| Region::new(DEFAULT_REGION_BYTES, false).unwrap())
    }

    fn half(&self) -> usize { self.bytes / 2 }

    /// Map the region if it is not mapped yet; the system's reason when it
    /// refuses.
    fn reserve(&self, st: &mut State) -> Result<(), String> {
        if st.base[CODE] != 0 { return Ok(()); }
        let mib = self.bytes >> 20;
        if self.refuse {
            return Err(format!("the code region of {mib} MiB was refused: the test seam refuses it{}", LIKELY_REFUSAL));
        }
        if self.data_apart {
            let code = map(self.half(), 0).map_err(|e| format!("the code region of {mib} MiB was refused: {e}{LIKELY_REFUSAL}"))?;
            let data = map(self.half(), code + (8usize << 30)).map_err(|e| format!("the data region was refused: {e}"))?;
            st.base = [code, data];
        } else {
            let p = map(self.bytes, 0).map_err(|e| format!("the code region of {mib} MiB was refused: {e}{LIKELY_REFUSAL}"))?;
            st.base = [p, p + self.half()];
        }
        let blocks = self.half() / BLOCK;
        st.taken = [vec![false; blocks], vec![false; blocks]];
        Ok(())
    }

    /// The first run of `n` free blocks of half `kind`, taken; its address
    /// and first block.
    fn take(&self, kind: usize, n: usize) -> Option<(usize, usize)> {
        let mut st = lock(&self.st);
        let t = &mut st.taken[kind];
        let mut run = 0;
        let mut at = None;
        for i in 0..t.len() {
            run = if t[i] { 0 } else { run + 1 };
            if run == n { at = Some(i + 1 - n); break; }
        }
        let first = at?;
        for b in &mut t[first..first + n] { *b = true; }
        st.in_use[kind] += n;
        st.high[kind] = st.high[kind].max(first + n);
        Some((st.base[kind] + first * BLOCK, first))
    }

    fn give(st: &mut State, kind: usize, first: usize, n: usize) {
        for b in &mut st.taken[kind][first..first + n] { *b = false; }
        st.in_use[kind] -= n;
    }

    /// The region's numbers: bytes, mapped (0 or 1), blocks of code and of
    /// data in use, the high-water marks in bytes (the end of the highest
    /// block ever taken in each half), arenas live, compiles, arenas given
    /// back, compiles refused, compiles that found it full.
    ///
    /// Inlined sends, part 2, step 0, item 3: then the bytes of each half
    /// resident now, up to its high-water mark (`mincore`, by page), so a
    /// launch's footprint can be split by what the code region holds.
    pub fn stats(&self) -> [u64; 13] {
        let st = lock(&self.st);
        let resident = |kind: usize| -> u64 {
            let (base, len) = (st.base[kind], st.high[kind] * BLOCK);
            if base == 0 || len == 0 { return 0; }
            let page = unsafe { libc::sysconf(libc::_SC_PAGESIZE) } as usize;
            let mut vec = vec![0 as libc::c_char; len.div_ceil(page)];
            let r = unsafe { libc::mincore(base as *mut libc::c_void, len, vec.as_mut_ptr() as *mut _) };
            if r != 0 { return u64::MAX; }
            (vec.iter().filter(|&&b| b & 1 != 0).count() * page) as u64
        };
        [self.bytes as u64, (st.base[CODE] != 0) as u64, st.in_use[CODE] as u64, st.in_use[DATA] as u64,
         (st.high[CODE] * BLOCK) as u64, (st.high[DATA] * BLOCK) as u64, st.live, st.compiles, st.given_back,
         st.refused, st.full, resident(CODE), resident(DATA)]
    }

    /// Unmap the region when no arena of it is live; false when one is.
    fn unmap(&self) -> bool {
        let mut st = lock(&self.st);
        if st.live != 0 { return false; }
        if st.base[CODE] != 0 {
            unsafe {
                if self.data_apart {
                    libc::munmap(st.base[CODE] as *mut libc::c_void, self.half());
                    libc::munmap(st.base[DATA] as *mut libc::c_void, self.half());
                } else {
                    libc::munmap(st.base[CODE] as *mut libc::c_void, self.bytes);
                }
            }
            st.base = [0, 0];
        }
        true
    }
}

/// What one compile took: runs of the region, filled in order.
struct Arena {
    region: &'static Region,
    /// (half, first block, blocks).
    runs: Vec<(usize, usize, usize)>,
    /// Each half's current run: next free byte and end.
    at: [usize; 2],
    end: [usize; 2],
    /// The code written, for the instruction cache.
    code: Vec<(usize, usize)>,
    /// Bytes handed out of each half.
    bytes: [u64; 2],
    /// The region had no run left for an allocation of this compile.
    full: bool,
    given_back: bool,
}

impl Arena {
    /// `size` bytes of half `kind`, or None when the region has no run left
    /// (the arena is then full and stays so).
    fn take(&mut self, size: usize, align: u64, kind: usize) -> Option<*mut u8> {
        let align = (align as usize).max(16);
        if self.full { return None; }
        let mut p = (self.at[kind] + align - 1) & !(align - 1);
        if self.at[kind] == 0 || p + size > self.end[kind] {
            let n = ((size + align + BLOCK - 1) / BLOCK).max(RUN_BLOCKS);
            match self.region.take(kind, n) {
                Some((addr, first)) => {
                    self.runs.push((kind, first, n));
                    self.at[kind] = addr;
                    self.end[kind] = addr + n * BLOCK;
                    if kind == CODE { self.code.push((addr, addr)); }
                    p = (addr + align - 1) & !(align - 1);
                }
                None => {
                    self.full = true;
                    return None;
                }
            }
        }
        self.at[kind] = p + size;
        self.bytes[kind] += size as u64;
        if kind == CODE {
            if let Some(last) = self.code.last_mut() { last.1 = p + size; }
        }
        Some(p as *mut u8)
    }

    /// Every run back to the region; once.
    fn give_back(&mut self) {
        if self.given_back { return; }
        self.given_back = true;
        let mut st = lock(&self.region.st);
        for &(kind, first, n) in &self.runs { Region::give(&mut st, kind, first, n); }
        st.live -= 1;
        st.given_back += 1;
        drop(st);
        self.runs.clear();
    }
}

/// The provider each compile's JIT module gets: its arena.
struct Provider(Arc<Mutex<Arena>>);

impl JITMemoryProvider for Provider {
    fn allocate(&mut self, size: usize, align: u64, kind: JITMemoryKind) -> std::io::Result<*mut u8> {
        let k = match kind { JITMemoryKind::Executable => CODE, _ => DATA };
        lock(&self.0).take(size, align, k)
            .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::OutOfMemory, "the code region is full"))
    }
    // The arena goes back with its owner (`Compiled::release`), never with
    // the module, which is dropped after the compile.
    unsafe fn free_memory(&mut self) {}
    // Protection is the region's (read-write-execute, write access per
    // thread on macOS) and the instruction cache is cleaned after write
    // access is given back (`lower_into`).
    fn finalize(&mut self, _bp: BranchProtection) -> ModuleResult<()> { Ok(()) }
}

/// Write access to memory mapped for JIT use, on this thread, while the
/// value lives (macOS; nothing on Linux). Given back by `drop`, a panic's
/// unwinding included.
struct Writing;

impl Writing {
    fn on(toggles: &mut u64) -> Writing {
        #[cfg(target_os = "macos")]
        unsafe { libc::pthread_jit_write_protect_np(0) };
        *toggles += 2;
        Writing
    }
}

impl Drop for Writing {
    fn drop(&mut self) {
        #[cfg(target_os = "macos")]
        unsafe { libc::pthread_jit_write_protect_np(1) };
    }
}

#[cfg(target_os = "macos")]
extern "C" {
    fn sys_icache_invalidate(start: *mut libc::c_void, len: usize);
}
#[cfg(target_os = "linux")]
extern "C" {
    fn __clear_cache(start: *mut libc::c_char, end: *mut libc::c_char);
}

fn clean_instruction_cache(from: usize, to: usize) {
    if to <= from { return; }
    #[cfg(target_os = "macos")]
    unsafe { sys_icache_invalidate(from as *mut libc::c_void, to - from) };
    #[cfg(target_os = "linux")]
    unsafe { __clear_cache(from as *mut libc::c_char, to as *mut libc::c_char) };
}

/// Code in memory: its descriptor and the arena it lies in.
pub struct Compiled {
    arena: Arc<Mutex<Arena>>,
    pub descriptor: *const u8,
    /// "name: reason" for each method the lowering declined.
    pub reasons: Vec<String>,
}

// The descriptor names code and tables no thread writes after the compile.
unsafe impl Send for Compiled {}

impl Compiled {
    /// The arena back to its region. Only when no thread can run the code.
    pub fn release(self) { lock(&self.arena).give_back(); }
}

/// What `kajo_lower_memory` reports (`MemoryReport` in
/// Sources/KajoAOT/Memory.swift reads it by offset: fourteen words, then
/// three doubles).
#[repr(C)]
#[derive(Default, Clone, Copy, Debug)]
pub struct KajoMemoryReport {
    pub descriptor: u64,
    pub methods: u64,
    pub groups: u64,
    pub declined: u64,
    pub resume_points: u64,
    pub functions: u64,
    pub code_bytes: u64,
    pub data_bytes: u64,
    pub toggles: u64,
    pub cause: u64,
    pub region_bytes: u64,
    pub region_code_high: u64,
    pub region_data_high: u64,
    pub region_live: u64,
    pub read_ms: f64,
    pub lower_ms: f64,
    pub memory_ms: f64,
}

/// The host's triple: code in memory is for this machine.
fn host_triple() -> &'static str {
    if cfg!(target_os = "linux") { "aarch64-unknown-linux-gnu" } else { "aarch64-apple-darwin" }
}

/// The facts lowered into `region`. Answers the code, or the cause and the
/// reason; the report is filled either way as far as the compile got.
pub fn lower_into(region: &'static Region, facts: &str, flags: u64, report: &mut KajoMemoryReport) -> Result<Compiled, (u64, String)> {
    let t0 = Instant::now();
    #[cfg(test)]
    if PANIC_FIRST.with(|p| p.replace(false)) { panic!("the test seam's panic before the facts are read"); }
    {
        let mut st = lock(&region.st);
        st.compiles += 1;
        if let Err(why) = region.reserve(&mut st) {
            st.refused += 1;
            return Err((CAUSE_REFUSED, why));
        }
        st.live += 1;
    }
    let arena = Arc::new(Mutex::new(Arena {
        region, runs: vec![], at: [0, 0], end: [0, 0], code: vec![], bytes: [0, 0], full: false, given_back: false,
    }));
    let fail = |arena: &Arc<Mutex<Arena>>, cause: u64, why: String| -> Result<Compiled, (u64, String)> {
        lock(arena).give_back();
        if cause == CAUSE_FULL { lock(&region.st).full += 1; }
        Err((cause, why))
    };
    let (mut k, methods) = match read_facts(facts) {
        Ok(x) => x,
        Err(why) => return fail(&arena, CAUSE_FACTS, why),
    };
    k.flags = flags;
    let t1 = Instant::now();
    report.read_ms = (t1 - t0).as_secs_f64() * 1e3;
    let isa = match target_for(host_triple(), flags, false) {
        Ok(i) => i,
        Err(why) => return fail(&arena, CAUSE_LOWERING, why),
    };
    let mut builder = JITBuilder::with_isa(isa, default_libcall_names());
    builder.memory_provider(Box::new(Provider(arena.clone())));
    let mut module = JITModule::new(builder);
    let lowered = {
        let _w = Writing::on(&mut report.toggles);
        let made = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            let l = match lower_all(&mut module, k, methods) {
                Ok(l) => l,
                Err(_) if lock(&arena).full => return Ok(None),
                Err(why) => return Err(why),
            };
            let t2 = Instant::now();
            module.finalize_definitions().map_err(|e| e.to_string())?;
            Ok::<_, String>(Some((l, t2)))
        }));
        made
    };
    let (l, t2) = match lowered {
        Ok(Ok(Some(x))) => x,
        Ok(Ok(None)) => {
            let a = lock(&arena);
            report.code_bytes = a.bytes[CODE];
            report.data_bytes = a.bytes[DATA];
            drop(a);
            return fail(&arena, CAUSE_FULL, format!("the code region of {} MiB is full", region.bytes >> 20));
        }
        Ok(Err(why)) => return fail(&arena, CAUSE_LOWERING, format!("the lowering failed: {why}")),
        Err(payload) => return fail(&arena, CAUSE_LOWERING, format!("the lowering failed: {}", crate::panic_text(&payload))),
    };
    report.lower_ms = (t2 - t1).as_secs_f64() * 1e3;
    let (descriptor, _) = module.get_finalized_data(l.module_data);
    drop(module);
    {
        let a = lock(&arena);
        for &(from, to) in &a.code { clean_instruction_cache(from, to); }
        report.code_bytes = a.bytes[CODE];
        report.data_bytes = a.bytes[DATA];
    }
    report.memory_ms = t2.elapsed().as_secs_f64() * 1e3;
    report.descriptor = descriptor as u64;
    report.methods = l.methods as u64;
    report.groups = l.groups as u64;
    report.declined = l.declined as u64;
    report.resume_points = l.resume_points as u64;
    report.functions = l.functions as u64;
    Ok(Compiled { arena, descriptor, reasons: l.reasons })
}

fn fill_region(region: &Region, report: &mut KajoMemoryReport) {
    let s = region.stats();
    report.region_bytes = s[0];
    report.region_code_high = s[4];
    report.region_data_high = s[5];
    report.region_live = s[6];
}

// MARK: the C interface

/// The memory front's interface version: these entries' arguments and
/// `KajoMemoryReport`'s shape. The Swift side refuses a library of another.
pub const MEMORY_ABI: u32 = 1;

#[no_mangle]
pub extern "C" fn kajo_lower_memory_abi() -> u32 { MEMORY_ABI }

/// The facts (`len` bytes of UTF-8) lowered into `region` (null: the
/// process's own). Answers the code's handle and fills `report` (its
/// `descriptor` is the module's); null when nothing was made, with the
/// cause in `report.cause` and the reason in `message`. On success the
/// message holds the declines, one a line.
///
/// # Safety
/// `facts` names `len` readable bytes or is null; `region` is null or a
/// region `kajo_lower_region_new` made and not freed; `report` is one
/// writable report; `message` names `message_len` writable bytes or is
/// null.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_memory(
    facts: *const u8, len: usize, flags: u64, region: *const Region, report: *mut KajoMemoryReport, message: *mut u8,
    message_len: usize,
) -> *mut Compiled {
    let bytes: &[u8] = if facts.is_null() || len == 0 { &[] } else { unsafe { std::slice::from_raw_parts(facts, len) } };
    let mut r = KajoMemoryReport::default();
    // Part 2b, step 0c: a panic anywhere inside is the cause `lowering`, not
    // the process's end (a panic out of an `extern "C"` function aborts).
    // `lower_into` catches its own lowering; this catches everything else.
    let made = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let region: &'static Region = if region.is_null() { Region::process() } else { unsafe { &*region } };
        let made = match std::str::from_utf8(bytes) {
            Err(_) => Err((CAUSE_FACTS, "the facts are not UTF-8".to_string())),
            Ok(text) => lower_into(region, text, flags, &mut r),
        };
        fill_region(region, &mut r);
        made
    })) {
        Ok(made) => made,
        Err(payload) => Err((CAUSE_LOWERING, format!("the lowering failed: {}", crate::panic_text(&payload)))),
    };
    match made {
        Ok(c) => {
            unsafe { *report = r };
            say(message, message_len, &c.reasons.join("\n"));
            Box::into_raw(Box::new(c))
        }
        Err((cause, why)) => {
            r.cause = cause;
            unsafe { *report = r };
            say(message, message_len, &why);
            std::ptr::null_mut()
        }
    }
}

/// The code's arena back to its region. Only when no thread can run the
/// code any more (the VM's end, after its workers were joined).
///
/// # Safety
/// `handle` is one `kajo_lower_memory` answered, released once.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_memory_release(handle: *mut Compiled) {
    if handle.is_null() { return; }
    unsafe { Box::from_raw(handle) }.release();
}

/// A region of its own of `bytes` (the tests' seam: a small region, or one
/// that refuses its mapping when `refuse` is not 0); null when the size is
/// outside the bounds. Nothing is mapped until its first compile.
#[no_mangle]
pub extern "C" fn kajo_lower_region_new(bytes: u64, refuse: u32) -> *const Region {
    match Region::new(bytes as usize, refuse != 0) {
        Ok(r) => Box::into_raw(Box::new(r)),
        Err(_) => std::ptr::null(),
    }
}

/// Unmap a region of its own when no arena of it is live: 1, else 0 (the
/// region stays). Its few bytes of state are kept: a handle is never
/// reused.
///
/// # Safety
/// `region` is one `kajo_lower_region_new` answered.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_region_free(region: *const Region) -> i32 {
    if region.is_null() { return 0; }
    unsafe { &*region }.unmap() as i32
}

/// A region's numbers (`Region::stats`, eleven words) into `out`; null is
/// the process's region.
///
/// # Safety
/// `region` is null or a region of its own; `out` names `n` writable words.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_region_stats(region: *const Region, out: *mut u64, n: usize) {
    let region: &Region = if region.is_null() { Region::process() } else { unsafe { &*region } };
    let s = region.stats();
    for (i, v) in s.iter().enumerate().take(n) { unsafe { *out.add(i) = *v }; }
}

#[cfg(test)]
thread_local! {
    /// The tests' seam: the next `lower_into` on this thread panics before
    /// it reads the facts (outside the part its own `catch_unwind` covers).
    static PANIC_FIRST: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Facts with every layout constant and no method: the shared
    /// functions, the trampoline and the tables, as a batch's fixed part.
    fn empty_facts() -> String { crate::tests::facts_with_constants() }

    fn compile(region: &'static Region) -> Result<(Compiled, KajoMemoryReport), (u64, String)> {
        let mut r = KajoMemoryReport::default();
        lower_into(region, &empty_facts(), 0, &mut r).map(|c| (c, r))
    }

    fn small(bytes: usize, refuse: bool) -> &'static Region { Box::leak(Box::new(Region::new(bytes, refuse).unwrap())) }

    fn word(d: *const u8, at: usize) -> usize { unsafe { (d.add(at) as *const u64).read_unaligned() as usize } }

    /// Part 2b, step 0c (docs/modules/native-tier-compile.md): a fault
    /// anywhere inside the C entry is a cause, never the process's end. A
    /// facts line that does not parse, whose text has a character across
    /// its 60th byte, panicked in the refusal's own message (a slice of a
    /// `str` inside a character), outside the part `catch_unwind` covered:
    /// on 5bdbdae this test aborts the test binary ("panic in a function
    /// that cannot unwind").
    #[test]
    fn a_line_cut_inside_a_character_is_a_refusal_not_the_process_end() {
        let mut facts = empty_facts();
        facts += &format!("lits {}\u{e9}x\n", "a".repeat(54));
        let mut r = KajoMemoryReport::default();
        let mut msg = [0u8; 256];
        let h = unsafe {
            kajo_lower_memory(facts.as_ptr(), facts.len(), 0, small(MIN_REGION_BYTES * 4, false), &mut r, msg.as_mut_ptr(), msg.len())
        };
        assert!(h.is_null());
        assert_eq!(r.cause, CAUSE_FACTS, "the line's refusal");
        let m = String::from_utf8_lossy(&msg);
        assert!(m.contains("does not parse"), "{m}");
    }

    /// Part 2b, step 0c: a panic outside the lowering's own catch (the
    /// tests' seam, before the facts are read) answers the cause `lowering`
    /// and nothing is made; the process goes on.
    #[test]
    fn a_panic_anywhere_inside_the_entry_is_the_cause_lowering() {
        PANIC_FIRST.with(|p| p.set(true));
        let facts = empty_facts();
        let mut r = KajoMemoryReport::default();
        let mut msg = [0u8; 256];
        let h = unsafe {
            kajo_lower_memory(facts.as_ptr(), facts.len(), 0, small(MIN_REGION_BYTES * 4, false), &mut r, msg.as_mut_ptr(), msg.len())
        };
        assert!(h.is_null());
        assert_eq!(r.cause, CAUSE_LOWERING);
        let m = String::from_utf8_lossy(&msg);
        assert!(m.contains("the test seam's panic"), "{m}");
    }

    /// Part 2c, step 0b (docs/modules/native-tier-compile.md): the
    /// provider answers a full region as an error, which cranelift-jit's
    /// `define_function` hands back, so the compile stops at the first
    /// allocation that does not fit. On 05d5915 it handed out heap memory
    /// and the compile went on to its end.
    #[test]
    fn a_full_arena_answers_an_error() {
        let region = small(MIN_REGION_BYTES, false);
        let (first, _) = compile(region).unwrap();
        let arena = Arc::new(Mutex::new(Arena {
            region, runs: vec![], at: [0, 0], end: [0, 0], code: vec![], bytes: [0, 0], full: false, given_back: false,
        }));
        lock(&region.st).live += 1;
        let mut p = Provider(arena.clone());
        let got = p.allocate(64, 16, JITMemoryKind::Executable);
        assert!(got.is_err(), "a full region handed out memory");
        lock(&arena).give_back();
        first.release();
    }

    /// Part 2c, step 0d: a refused region's message names its likely reason
    /// (on macOS a hardened process signed without the allow-jit
    /// entitlement). On 05d5915 it named the system's error alone.
    #[test]
    fn a_refused_region_names_its_likely_reason() {
        match compile(small(MIN_REGION_BYTES, true)) {
            Err((cause, why)) => {
                assert_eq!(cause, CAUSE_REFUSED);
                #[cfg(target_os = "macos")]
                assert!(why.contains("com.apple.security.cs.allow-jit"), "{why}");
                #[cfg(not(target_os = "macos"))]
                assert!(why.contains("was refused"), "{why}");
            }
            Ok(_) => panic!("the seam's region mapped"),
        }
    }

    #[test]
    fn a_compile_answers_a_descriptor_and_writes_with_two_toggles() {
        let region = small(MIN_REGION_BYTES * 4, false);
        let (c, r) = compile(region).unwrap();
        assert_eq!(r.methods, 0);
        assert!(r.functions >= 12);
        assert!(r.code_bytes > 0 && r.data_bytes > 0);
        assert_eq!(r.toggles, 2);
        assert_eq!(word(c.descriptor, 0), 8, "the magic the facts gave");
        assert!(word(c.descriptor, 88) != 0, "the trampoline");
        c.release();
        assert_eq!(region.stats()[6], 0);
    }

    /// Every table the code reads is within reach of the code: the
    /// descriptor's groups and resume tables, and the descriptor itself, lie
    /// in the region's data half, less than the region's size from the
    /// trampoline. Fails with the data in a mapping of its own
    /// (`KAJO_LOWER_BROKEN_DATA_APART=1`, by hand).
    #[test]
    fn code_and_data_are_within_reach() {
        let region = small(MIN_REGION_BYTES * 4, false);
        let (c, _) = compile(region).expect("a compile");
        let enter = word(c.descriptor, 88);
        for at in [c.descriptor as usize, word(c.descriptor, 64), word(c.descriptor, 80)] {
            assert!(at.abs_diff(enter) < region.bytes, "a table {at:#x} is {} bytes from the code {enter:#x}", at.abs_diff(enter));
        }
        let st = lock(&region.st);
        assert!(enter >= st.base[CODE] && enter < st.base[CODE] + region.half());
        assert!(word(c.descriptor, 64) >= st.base[DATA] && word(c.descriptor, 64) < st.base[DATA] + region.half());
        drop(st);
        c.release();
    }

    #[test]
    fn a_full_region_is_a_cause_and_gives_back_what_it_took() {
        let region = small(MIN_REGION_BYTES, false);
        let (first, _) = compile(region).unwrap();
        let second = compile(region);
        match second {
            Err((cause, why)) => {
                assert_eq!(cause, CAUSE_FULL);
                assert!(why.contains("is full"), "{why}");
            }
            Ok(_) => panic!("a second compile fit in one run a half"),
        }
        let s = region.stats();
        assert_eq!((s[6], s[10]), (1, 1), "one arena live, one compile found it full");
        first.release();
        let (third, _) = compile(region).unwrap();
        third.release();
        let s = region.stats();
        assert_eq!((s[2], s[3], s[6], s[8]), (0, 0, 0, 3), "everything given back");
    }

    #[test]
    fn a_refused_region_is_a_cause_and_maps_nothing() {
        let region = small(MIN_REGION_BYTES, true);
        match compile(region) {
            Err((cause, why)) => {
                assert_eq!(cause, CAUSE_REFUSED);
                assert!(why.contains("was refused"), "{why}");
            }
            Ok(_) => panic!("the seam's region mapped"),
        }
        let s = region.stats();
        assert_eq!((s[1], s[6], s[9]), (0, 0, 1));
    }

    #[test]
    fn facts_refused_give_back_their_arena() {
        let region = small(MIN_REGION_BYTES, false);
        let mut r = KajoMemoryReport::default();
        assert_eq!(lower_into(region, "kajo-facts 1\n", 0, &mut r).err().unwrap().0, CAUSE_FACTS);
        assert_eq!(region.stats()[6], 0);
    }

    /// More compiles than the region holds, each given back: the high-water
    /// mark stays one run a half (one block: unit 0 alone fits in one).
    #[test]
    fn many_compiles_given_back_fit_a_region_that_holds_one() {
        let region = small(MIN_REGION_BYTES, false);
        for _ in 0..20 { compile(region).unwrap().0.release(); }
        let s = region.stats();
        assert_eq!((s[4], s[5]), ((RUN_BLOCKS * BLOCK) as u64, (RUN_BLOCKS * BLOCK) as u64));
        assert_eq!((s[6], s[7], s[8]), (0, 20, 20));
    }

    /// Two threads compile into one region at once: their arenas are
    /// disjoint and all go back.
    #[test]
    fn two_threads_compile_at_once_into_disjoint_arenas() {
        let region = small(MIN_REGION_BYTES * 16, false);
        let spans = |c: &Compiled| -> Vec<(usize, usize, usize)> { lock(&c.arena).runs.clone() };
        let t: Vec<_> = (0..2).map(|_| std::thread::spawn(move || {
            let mut kept = vec![];
            for _ in 0..4 { kept.push(compile(region).unwrap().0); }
            kept
        })).collect();
        let all: Vec<Compiled> = t.into_iter().flat_map(|h| h.join().unwrap()).collect();
        let mut runs: Vec<(usize, usize, usize)> = all.iter().flat_map(spans).collect();
        runs.sort();
        for w in runs.windows(2) {
            assert!(w[0].0 != w[1].0 || w[0].1 + w[0].2 <= w[1].1, "overlapping runs {:?}", w);
        }
        for c in all { c.release(); }
        let s = region.stats();
        assert_eq!((s[2], s[3], s[6]), (0, 0, 0));
        assert!(region.unmap());
    }

    #[test]
    fn a_region_outside_its_bounds_is_refused() {
        assert!(Region::new(MIN_REGION_BYTES - 1, false).is_err());
        assert!(Region::new(MAX_REGION_BYTES + 1, false).is_err());
        assert!(kajo_lower_region_new(0, 0).is_null());
    }
}
