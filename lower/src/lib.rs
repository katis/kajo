// Kajo's native engine, the lowering (docs/modules/cranelift-release.md,
// part 2; ADR 0015): an image's methods to machine code with Cranelift.
//
// `kajo aot` hands this library the method facts (`NativeMethodInfo`) and
// the layout constants as text and gets one object file back that holds
// the module (since part 5 the only producer's): per group an
// activation, a hot function per resume point and a cold function entered
// at any pc, the resume and group tables, and the descriptor
// `kajo_native_module` (Sources/KajoVM/Native/NativeBinding.swift). It
// followed AOT 1's generator rule for rule (docs/modules/aot.md), in the
// shape Cranelift needs (experiments/cranelift-backend/RESULTS.md):
//
//  - a function takes six words (s, fp, hdr, a, b, c) in the tail convention;
//  - a hot function holds no ordinary call: a slow path flushes the operands
//    to the frame and tail-calls a shared function, which calls the VM and
//    tail-calls the function that continues.
//
// The convention between a module's functions is the module's own: the VM
// enters through the descriptor's `enter` and gets functions back only from
// the module's tables. A change to a slow path, a frame word, a barrier or
// the bytecode set is made here; the layout hash catches offsets, not
// semantics.

#![allow(deprecated)] // the `_imm` builders: one width here, so no extension to choose

use std::collections::{BTreeSet, HashMap};
use std::time::Instant;

use cranelift_codegen::ir::condcodes::{FloatCC, IntCC};
use cranelift_codegen::ir::{
    types, AbiParam, Block, FuncRef, InstBuilder, JumpTableData, MemFlagsData, SigRef, Signature, Value,
};
use cranelift_codegen::isa::{self, CallConv, OwnedTargetIsa};
use cranelift_codegen::settings::{self, Configurable};
use cranelift_codegen::Context;
use cranelift_frontend::{FunctionBuilder, FunctionBuilderContext, Variable};
use cranelift_module::{default_libcall_names, DataDescription, DataId, FuncId, Linkage, Module, ModuleError};
use cranelift_object::{ObjectBuilder, ObjectModule};

const I: types::Type = types::I64;

/// The descriptor's and the group record's shapes (`ModuleOffset`,
/// `GroupOffset` in Sources/KajoVM/Native/NativeBinding.swift). The native
/// tier's core, part 2 (interface version 2): the descriptor ends with the
/// unit's resume base and its unit number, the group record with its unit.
// The descriptor's (`KModule`) and a group record's (`KGroup`) offsets,
// mirrored by hand in Swift (`ModuleOffset`, `GroupOffset` in
// Sources/KajoVM/Native/NativeBinding.swift). No hash covers them; the
// fixture `lower/record-offsets.txt` names each, and a test on each side
// reads it (inlined sends, part 1a, step 0: `the_records_offsets_are_the_fixtures`
// here, `theRecordOffsetsAreTheFixtures` in NativeLayoutTests).
const MODULE_SIZE: usize = 128;
const MOD_MAGIC: usize = 0;
const MOD_VERSION: usize = 8;
const MOD_LAYOUT0: usize = 16;
const MOD_LAYOUT1: usize = 24;
const MOD_NIL: usize = 32;
const MOD_TRUE: usize = 40;
const MOD_FALSE: usize = 48;
const MOD_GROUP_COUNT: usize = 56;
const MOD_GROUPS: usize = 64;
const MOD_RESUME_COUNT: usize = 72;
const MOD_RESUME: usize = 80;
const MOD_ENTER: usize = 88;
const MOD_GENERATED: usize = 96;
const MOD_DECLINED: usize = 104;
const MOD_RESUME_BASE: usize = 112;
const MOD_UNIT: usize = 120;
const GROUP_STRIDE: usize = 64;
const GROUP_H0: usize = 0;
const GROUP_H1: usize = 8;
const GROUP_ACTIVATE: usize = 16;
const GROUP_COLD: usize = 24;
const GROUP_RX: usize = 32;
const GROUP_DEPTH: usize = 40;
const GROUP_CODE_LEN: usize = 48;
const GROUP_UNIT: i64 = 56;
const RESUME_STRIDE: usize = 16;
const RESUME_FN: usize = 0;
const RESUME_PC: usize = 8;
const RESUME_DEPTH: usize = 12;

/// A group record's plain words (the four addresses are relocations).
fn put_group_words(gbytes: &mut [u8], at: usize, h0: u64, h1: u64, code_len: u64, unit: u64) {
    put64(gbytes, at + GROUP_H0, h0);
    put64(gbytes, at + GROUP_H1, h1);
    put64(gbytes, at + GROUP_CODE_LEN, code_len);
    put64(gbytes, at + GROUP_UNIT as usize, unit);
}

/// The descriptor's plain words (the groups, the resume table and `enter`
/// are relocations).
#[allow(clippy::too_many_arguments)]
fn put_module_words(mb: &mut [u8], magic: u64, version: u64, layout: (u64, u64), nft: (u64, u64, u64), groups: u64,
                    resume_count: u64, generated: u64, declined: u64, resume_base: u64, unit: u64) {
    put64(mb, MOD_MAGIC, magic);
    put64(mb, MOD_VERSION, version);
    put64(mb, MOD_LAYOUT0, layout.0);
    put64(mb, MOD_LAYOUT1, layout.1);
    put64(mb, MOD_NIL, nft.0);
    put64(mb, MOD_TRUE, nft.1);
    put64(mb, MOD_FALSE, nft.2);
    put64(mb, MOD_GROUP_COUNT, groups);
    put64(mb, MOD_RESUME_COUNT, resume_count);
    put64(mb, MOD_GENERATED, generated);
    put64(mb, MOD_DECLINED, declined);
    put64(mb, MOD_RESUME_BASE, resume_base);
    put64(mb, MOD_UNIT, unit);
}

/// `kajo_lower_object`'s flags. The first turns Cranelift's verifier on;
/// the others are the tests' broken variants (docs/modules/cranelift-release.md,
/// Tests): a send that does not count, a backward jump's poll with the
/// operands left out of the frame, a special send's slow path that flushes
/// the SmallInteger 7 for every operand, and a function entry that takes
/// the SmallInteger 7 for every operand below the top.
pub const LOWER_VERIFY: u64 = 1;
pub const LOWER_BROKEN_NO_SEND_COUNT: u64 = 2;
pub const LOWER_BROKEN_NO_FLUSH_AT_POLL: u64 = 4;
pub const LOWER_BROKEN_WRONG_FLUSH: u64 = 8;
pub const LOWER_BROKEN_WRONG_RELOAD: u64 = 16;
/// Part 3, step 0 (review F2): the inline store as a plain store, not the
/// post-store check's seq_cst one; and the young barrier with its
/// remember left out.
pub const LOWER_BROKEN_PLAIN_STORE: u64 = 32;
pub const LOWER_BROKEN_NO_REMEMBER: u64 = 64;
/// Part 3, step 2 (docs/modules/cranelift-release-part-3.md, the choice):
/// the code shapes step 1's rule chose, each a switch so that the gates can
/// run without it. The SmallFloat path where a SmallFloat literal or
/// another float-path operation comes just before an arithmetic or a
/// comparison; a hot function after the special sends with no inline path
/// (`/`, `//`, `\\`, `at:put:`, `size`); a comparison and the conditional
/// jump after it as one branch; the post-store check's two tests as two
/// branches.
pub const LOWER_FLOAT_PATH: u64 = 128;
pub const LOWER_HOT_SPECIAL: u64 = 256;
pub const LOWER_FUSE_COMPARE: u64 = 512;
pub const LOWER_SPLIT_STORE_CHECK: u64 = 1024;
/// The float path's broken variants (tests only): a result encoded with no
/// test that it fits a SmallFloat, and an operand decoded as a SmallFloat
/// with no test of its tag.
pub const LOWER_BROKEN_FLOAT_NO_FIT: u64 = 2048;
pub const LOWER_BROKEN_FLOAT_NO_TAG: u64 = 4096;
/// The size part (docs/modules/cranelift-release-size.md, the choice): a
/// send in a cold function is one tail call of the shared `k_send` (the
/// poll, the count, the probe and the native activation; a miss and a
/// method with no native code tail-call `k_send_rest`). `k_send` holds no
/// ordinary call, so it saves no register. Hot functions keep their sends
/// inline. And its broken variant (tests only): `k_send` that does not
/// count the send.
pub const LOWER_COLD_SEND_HELPER: u64 = 8192;
pub const LOWER_BROKEN_HELPER_NO_COUNT: u64 = 16384;
/// Part 5 (docs/modules/cranelift-release-part-5.md): the store table.
/// Every store the lowering builds carries a source location naming its
/// purpose (`STORE_FRAME` the Process's frame through fp, hdr or a new
/// frame's header; `STORE_WORKER` the worker's own state through s;
/// `STORE_HEAP` the inline store's atomic store); with this flag the
/// object's file gets a companion `<path>.stores`, a row per store range
/// of each compiled function (symbol, start, end, purpose), which
/// `native-cc` checks every store instruction of the object against. And
/// the conflict half's broken variant (tests only): the inline store
/// without its post-store check.
pub const LOWER_STORE_TABLE: u64 = 32768;
pub const LOWER_BROKEN_NO_CONFLICT: u64 = 65536;
/// The native tier's core, part 2 (docs/modules/native-tier-core.md): a
/// generated return counts, in the worker's `W_NCROSS`, the returns into a
/// caller whose group belongs to another unit (the group record's unit word
/// against the facts' `UNIT`). The test vehicle's units are made with it so
/// that "a return crossed units" is a number; the product's code is not.
pub const LOWER_COUNT_UNIT_RETURNS: u64 = 131072;
/// Inlined sends, part 1b (docs/modules/inlined-sends.md; ADR 0016): a plain
/// send whose method has an eligible callee in the facts (`inline` lines, a
/// worker's guess) runs the callee's body in the caller behind the send's
/// own probe, with no frame; anything its inline forms do not take writes
/// the callee's frame and leaves through `k_inline_out` (VT_INLINE_OUT).
/// Set by the compile thread only (`kajo aot` never inlines).
pub const LOWER_INLINE: u64 = 262144;
/// Part 1b's broken variants (the tests' switches): the way out writes no
/// frame; the frame's caller pc is the send's own pc, not the one after it;
/// no room check before the body; the probe's method compare left out (the
/// body runs for any method the cache line names).
pub const LOWER_BROKEN_INLINE_NO_FRAME: u64 = 524288;
pub const LOWER_BROKEN_INLINE_WRONG_PC: u64 = 1048576;
pub const LOWER_BROKEN_INLINE_NO_ROOM: u64 = 2097152;
pub const LOWER_BROKEN_INLINE_NO_COMPARE: u64 = 4194304;
/// Inlined sends, part 2, step 1 (docs/modules/inlined-sends.md): inline
/// forms for `size` (an Array, a ByteArray below the long-bytes sentinel),
/// `at:put:` (an Array) and `//` and `\\` (two SmallIntegers), each the
/// cases `specialFastPath` takes and no more, everything else `k_special`
/// as before. Set by the compile thread only (`kajo aot` never sets it).
pub const LOWER_SPECIAL_FORMS: u64 = 1 << 23;
/// Step 2: where a special send's inline form does not apply and its
/// receiver is of a class the VM's fast path does not take for the
/// selector, the code makes the send itself (the plain send's code with the
/// special selector's Symbol), and a special site takes an eligible guessed
/// callee as a plain site does. Compile thread only.
pub const LOWER_SPECIAL_SENDS: u64 = 1 << 24;
/// Step 1's broken variants (the tests' switches): no bounds check in
/// `at:put:`; no read-only check in `at:put:`; no post-store check in
/// `at:put:`; a truncating `//` and `\\` (no floor).
pub const LOWER_BROKEN_FORM_NO_BOUNDS: u64 = 1 << 25;
pub const LOWER_BROKEN_FORM_NO_READONLY: u64 = 1 << 26;
pub const LOWER_BROKEN_FORM_NO_CHECK: u64 = 1 << 27;
pub const LOWER_BROKEN_FORM_TRUNC_DIV: u64 = 1 << 28;
/// Step 2's broken variants: the selector of the next special index; one
/// argument fewer than the opcode's (when it has one); a SmallInteger
/// receiver sent instead of left to the VM.
pub const LOWER_BROKEN_SEND_WRONG_SELECTOR: u64 = 1 << 29;
pub const LOWER_BROKEN_SEND_WRONG_ARGC: u64 = 1 << 30;
pub const LOWER_BROKEN_SEND_NUMBER: u64 = 1 << 31;
/// Inlined sends, part 3, step 0 (docs/modules/inlined-sends.md): the
/// twin of `LOWER_BROKEN_PLAIN_STORE` for the heap stores the compile
/// thread's shapes make (the `at:put:` form's, an inlined body's): a plain
/// store, not the seq_cst one; the store table's check names it (tests
/// only). The flags past bit 31 are this part's.
pub const LOWER_BROKEN_FORM_PLAIN_STORE: u64 = 1 << 32;
/// Inlined sends, part 3, step 2: a primitive method's activation answers
/// the commonest primitives itself (`byteAt:`, `slotAt:`, `byteSize`,
/// `bitAnd:`, `identityHash`, `scalarAt:`, `scalarSizeAt:`; `F::prim_form`),
/// each the cases the VM's primitive answers with no allocation, stop or
/// failure, everything else `k_prim` as before. Compile thread only.
pub const LOWER_PRIM_FORMS: u64 = 1 << 33;
/// Step 3: `class_of` in compiled code (the class table read through the
/// object memory's shared state, `F::class_oop`), and a hot pc after
/// `push_closure` and `push_new_array` so that the method goes on in
/// straight code after the VM ran the instruction. Compile thread only.
pub const LOWER_EXEC_FORMS: u64 = 1 << 34;
/// Step 2's broken variants (the tests' switches): the upper bound left
/// out; the long-object test left out (`byteSize`); `slotAt:` with the
/// barrier word ignored.
pub const LOWER_BROKEN_PRIM_NO_BOUNDS: u64 = 1 << 35;
pub const LOWER_BROKEN_PRIM_NO_LONG: u64 = 1 << 36;
pub const LOWER_BROKEN_PRIM_NO_BARRIER: u64 = 1 << 37;
/// Inlined sends, part 4 (docs/modules/inlined-sends.md, "Part 4:
/// allocation in compiled code"): a closure whose block needs no home made
/// in compiled code with the VM's own bump (`F::form_closure`,
/// `F::alloc_young`), and primitives 4 and 3 of a fixed or variable pointer
/// class in their method's activation (`F::alloc_prim`). The compile
/// thread's only: `kajo aot` never sets them.
pub const LOWER_ALLOC_FORMS: u64 = 1 << 38;
pub const LOWER_ALLOC_PRIMS: u64 = 1 << 39;
/// Their broken variants, each a test's: no bump of the stash's `next`, no
/// back reference, the `end` test left out, the `fastLimit` test left out,
/// the young mark left out of the header, the state word stored first, and
/// the closure's values stored with no test.
pub const LOWER_BROKEN_ALLOC_NO_NEXT: u64 = 1 << 40;
pub const LOWER_BROKEN_ALLOC_NO_BACKREF: u64 = 1 << 41;
pub const LOWER_BROKEN_ALLOC_NO_END: u64 = 1 << 42;
pub const LOWER_BROKEN_ALLOC_NO_FASTLIMIT: u64 = 1 << 43;
pub const LOWER_BROKEN_ALLOC_NO_YOUNG_MARK: u64 = 1 << 44;
pub const LOWER_BROKEN_ALLOC_STATE_FIRST: u64 = 1 << 45;
pub const LOWER_BROKEN_ALLOC_NO_VALUE_TEST: u64 = 1 << 46;
/// Calling C, part 1, part 0 b (docs/modules/ffi-call.md): `basicNew:`'s
/// form with no test that a fixed class takes size 0, the broken variant of
/// the refusals' own test.
pub const LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE: u64 = 1 << 47;
/// The purposes, 1000 apart: a source location is kept relative to the
/// function's first one, and a difference of -1 would read as none.
pub const STORE_FRAME: u32 = 1000;
pub const STORE_WORKER: u32 = 2000;
pub const STORE_HEAP: u32 = 3000;
/// Inlined sends, part 4: an allocation's stores, each plain, the state
/// word's last (`F::alloc_young`; scripts/store-check.awk reads the order):
/// the nursery's state (`top`, the stash's `next`), a fresh body, a fresh
/// entry's header, a fresh entry's state word.
pub const STORE_NURSERY: u32 = 4000;
pub const STORE_FRESH_BODY: u32 = 5000;
pub const STORE_FRESH_HEADER: u32 = 6000;
pub const STORE_FRESH_STATE: u32 = 7000;

thread_local! {
    /// The store table of the module being lowered on this thread.
    static STORES: std::cell::RefCell<String> = const { std::cell::RefCell::new(String::new()) };
}

/// The store ranges of the function `id` just compiled into `ctx`, as rows
/// of the table, when `flags` asks for it.
fn record_stores(module: &dyn Module, id: FuncId, ctx: &Context, flags: u64) {
    if flags & LOWER_STORE_TABLE == 0 { return; }
    let name = module.declarations().get_function_decl(id).name.clone().unwrap_or_default();
    let base = ctx.func.params.base_srcloc();
    let Some(cc) = ctx.compiled_code() else { return };
    STORES.with(|s| {
        let mut s = s.borrow_mut();
        for m in cc.buffer.get_srclocs_sorted() {
            let loc = if m.loc.is_rel() { m.loc.relocate(base) } else { m.loc.as_abs() };
            if loc.is_default() { continue; }
            s.push_str(&format!("{name} {} {} {}\n", m.start, m.end, loc.bits() / 1000));
        }
    });
}

// MARK: the dump

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Op {
    PushTemp, PushLit, PushSelf, PushIvar, StoreTemp, StoreIvar, Pop, Dup, PushNil, PushTrue, PushFalse, PushInt,
    Send, ReturnTop, ReturnSelf, Jump, JumpIfTrue, JumpIfFalse, Add, Sub, Mul, Lt, Gt, Le, Ge, Eq, Identical, Div,
    IntDiv, Mod, Ne, NotIdentical, At, AtPut, Size, ClassOf, Value, Value1, Value2, IsNil, NotNil, SendSuper,
    PushClosure, PushNewArray, PushTvSlot, StoreTvSlot, PushThisContext, BlockReturn, NonlocalReturn, Ext, Other,
}

fn op_of(m: &str) -> Op {
    match m {
        "push_temp" => Op::PushTemp, "push_lit" => Op::PushLit, "push_self" => Op::PushSelf,
        "push_ivar" => Op::PushIvar, "store_temp" => Op::StoreTemp, "store_ivar" => Op::StoreIvar,
        "pop" => Op::Pop, "dup" => Op::Dup, "push_nil" => Op::PushNil, "push_true" => Op::PushTrue,
        "push_false" => Op::PushFalse, "push_int" => Op::PushInt, "send" => Op::Send,
        "return_top" => Op::ReturnTop, "return_self" => Op::ReturnSelf, "jump" => Op::Jump,
        "jump_if_true" => Op::JumpIfTrue, "jump_if_false" => Op::JumpIfFalse, "add" => Op::Add, "sub" => Op::Sub,
        "mul" => Op::Mul, "lt" => Op::Lt, "gt" => Op::Gt, "le" => Op::Le, "ge" => Op::Ge, "eq" => Op::Eq,
        "identical" => Op::Identical, "div" => Op::Div, "int_div" => Op::IntDiv, "mod" => Op::Mod, "ne" => Op::Ne,
        "not_identical" => Op::NotIdentical, "at" => Op::At, "at_put" => Op::AtPut, "size" => Op::Size,
        "class_of" => Op::ClassOf, "value" => Op::Value, "value1" => Op::Value1, "value2" => Op::Value2,
        "is_nil" => Op::IsNil, "not_nil" => Op::NotNil, "send_super" => Op::SendSuper,
        "push_closure" => Op::PushClosure, "push_new_array" => Op::PushNewArray, "push_tv_slot" => Op::PushTvSlot,
        "store_tv_slot" => Op::StoreTvSlot, "push_this_context" => Op::PushThisContext,
        "block_return" => Op::BlockReturn, "nonlocal_return" => Op::NonlocalReturn, "ext" => Op::Ext,
        _ => Op::Other,
    }
}

#[derive(Clone)]
pub struct Ins {
    raw: i64,
    op: Op,
    offset: i64,
    length: i64,
    a: i64,
    b: i64,
    extended: bool,
    depth: i64,
    is_jump: bool,
    special_argc: i64,
}

pub struct Method {
    /// Part 1b: the method's oop (the facts' first field), its flags and
    /// its selector, and the callees the asking worker guessed for its
    /// plain sends (`inline` lines; none without them).
    oop: u64,
    flags: i64,
    selector: u64,
    inl: Vec<Method>,
    argc: i64,
    temps: i64,
    max_stack: i64,
    primitive: i64,
    copied: i64,
    code_len: i64,
    h0: u64,
    h1: u64,
    is_block: bool,
    name: String,
    lits: Vec<u64>,
    /// Part 4: the literal indexes of the block methods that need a home
    /// (the facts' `bhome` line).
    home_lits: Vec<i64>,
    ins: Vec<Ins>,
    at: HashMap<i64, usize>,
}

/// The layout constants the generated code reads (NativeLayout.constants).
pub struct K {
    m: HashMap<String, u64>,
    /// `LOWER_*` bits: the verifier and the tests' broken variants.
    pub flags: u64,
    w_countdown: i64, w_flag: i64, flag_barrier_word: i64, w_sends: i64, w_cache: i64, w_stackbase: i64,
    w_stackend: i64, w_table: i64, w_heap: i64, w_ntab: i64, w_vt: i64, w_out_fp: i64, w_out_hdr: i64,
    w_out_v: i64, w_out_pc: i64, w_nsends: i64, w_nreturns: i64, cache_entries: i64, cache_stride: i64,
    cache_cls: i64, cache_sel: i64, cache_method: i64, class_mask: i64, count_mask: i64, count_shift: i64,
    bytes_bit: i64, readonly_bit: i64, young_bit: i64, nursery_mask: i64, relocating_bit: i64,
    site_ivar: i64, site_tv: i64, tag_mask: i64, cls_smallint: i64, cls_smallfloat: i64, cls_character: i64,
    cls_array: i64, cls_blockclosure: i64, closure_method: i64, closure_receiver: i64, closure_size: i64,
    w_closure_activations: i64, f_method: i64, f_caller_pc: i64, f_caller_fp: i64, f_caller_hdr: i64,
    f_context: i64, hw: i64, empty_context: i64, nilv: i64, truev: i64, falsev: i64, op_add: i64, op_notnil: i64,
    op_value: i64,
    /// The size part, step 0: the worker's count of the inline SmallFloat
    /// path's answers (`FloatPathCounters.nativeFloatAnswers`).
    w_nfloats: i64,
    /// The native tier's core, part 2: the one resume table's address in the
    /// worker's state (part 1's position 3, arm W), and the worker's count of
    /// returns that crossed units (`LOWER_COUNT_UNIT_RETURNS`).
    w_resume: i64,
    w_ncross: i64,
    /// The iPhone's speed on `walk`, part 2: the activation primitives,
    /// which keep VT_INVOKE (every other primitive method's activation is
    /// `k_prim`).
    act_prim_first: i64,
    act_prim_last: i64,
    /// Inlined sends, part 1b: the worker's counts of inlined sends run and
    /// of sends at an inlined site that took the plain way.
    w_ninline: i64,
    w_ninline_plain: i64,
    /// Inlined sends, part 2: the class indexes the forms and the special
    /// sends tell apart (ByteArray, Float, the two LargeIntegers), the long
    /// byte objects' sentinel, the worker's words the forms and the special
    /// sends bump, and the special selectors' oops by index (`SPECIAL_SEL_<i>`,
    /// not layout: the image's).
    cls_bytearray: i64,
    cls_float: i64,
    cls_lpi: i64,
    cls_lni: i64,
    long_bytes_from: i64,
    w_nform_size: i64,
    w_nform_divmod: i64,
    w_nform_atput: i64,
    w_nspecial_sends: i64,
    special_sel: Vec<i64>,
    /// Inlined sends, part 3, step 2: String's and Symbol's class indexes,
    /// the Character tag, and the worker's words the primitive forms bump
    /// (`Worker.part3`), by primitive: 132, 117, 133, 54, 19, 124, 136.
    cls_string: i64,
    cls_symbol: i64,
    char_tag: i64,
    w_nprim: [i64; 7],
    w_nexec_classof: i64,
    /// Step 3: the worker's object memory's shared state, its collector's
    /// state, and the class table's storage pointer in it.
    w_om_shared: i64,
    shared_gc: i64,
    gc_class_table: i64,
    /// Part 4: the worker's `young` pointer, its `NurseryAlloc`'s words,
    /// the back reference's shift, the largest small object, a closure's
    /// home, the class formats and the class count, a class's index slot,
    /// the format's fields, and the part's words of the worker.
    w_young: i64,
    na_top: i64, na_end: i64, na_fastlimit: i64, na_youngmark: i64, na_base: i64, na_next: i64, na_count: i64,
    backref_shift: i64,
    max_slots: i64,
    closure_home: i64,
    gc_class_formats: i64,
    gc_class_count: i64,
    class_index_slot: i64,
    fmt_named_mask: i64, fmt_kind_shift: i64, fmt_sealed: i64, fmt_behaviors: i64,
    w_nalloc_closure: i64, w_nalloc_basicnew: i64, w_nalloc_basicnewn: i64,
    /// A method's literal frame and flags slots and the flag `needsHome`
    /// (the closure form reads the block method at run time).
    method_literals: i64, method_flags: i64, mflag_needs_home: i64,
}

impl K {
    fn new(m: HashMap<String, u64>) -> Result<K, String> {
        let missing = std::cell::RefCell::new(None::<String>);
        let g = |n: &str| -> i64 {
            match m.get(n) {
                Some(v) => *v as i64,
                None => {
                    missing.borrow_mut().get_or_insert(n.to_string());
                    0
                }
            }
        };
        for n in ["MAGIC", "FORMAT_VERSION", "LAYOUT_HASH0", "LAYOUT_HASH1"] { g(n); }
        let k = K {
            w_countdown: g("W_COUNTDOWN"), w_flag: g("W_FLAG"), flag_barrier_word: g("FLAG_BARRIER_WORD"),
            w_sends: g("W_SENDS"), w_cache: g("W_CACHE"), w_stackbase: g("W_STACKBASE"),
            w_stackend: g("W_STACKEND"), w_table: g("W_TABLE"), w_heap: g("W_HEAP"), w_ntab: g("W_NTAB"),
            w_vt: g("W_VT"), w_out_fp: g("W_OUT_FP"), w_out_hdr: g("W_OUT_HDR"), w_out_v: g("W_OUT_V"),
            w_out_pc: g("W_OUT_PC"), w_nsends: g("W_NSENDS"), w_nreturns: g("W_NRETURNS"),
            cache_entries: g("CACHE_ENTRIES"), cache_stride: g("CACHE_STRIDE"), cache_cls: g("CACHE_CLS"),
            cache_sel: g("CACHE_SEL"), cache_method: g("CACHE_METHOD"), class_mask: g("HDR_CLASS_MASK"),
            count_mask: g("HDR_COUNT_MASK"), count_shift: g("HDR_COUNT_SHIFT"), bytes_bit: g("HDR_BYTES_BIT"),
            readonly_bit: g("HDR_READONLY_BIT"), young_bit: g("HDR_YOUNG_BIT"),
            nursery_mask: g("HDR_YOUNG_NURSERY_MASK"), relocating_bit: g("ENTRY_RELOCATING_BIT"),
            site_ivar: g("SITE_STORE_IVAR"), site_tv: g("SITE_STORE_TEMP_VECTOR"), tag_mask: g("OOP_TAG_MASK"),
            cls_smallint: g("CLS_SMALLINTEGER"), cls_smallfloat: g("CLS_SMALLFLOAT"),
            cls_character: g("CLS_CHARACTER"), cls_array: g("CLS_ARRAY"), cls_blockclosure: g("CLS_BLOCKCLOSURE"),
            closure_method: g("CLOSURE_METHOD"), closure_receiver: g("CLOSURE_RECEIVER"),
            closure_size: g("CLOSURE_SIZE"), w_closure_activations: g("W_CLOSURE_ACTIVATIONS"),
            f_method: g("FRAME_METHOD"), f_caller_pc: g("FRAME_CALLER_PC"), f_caller_fp: g("FRAME_CALLER_FP"),
            f_caller_hdr: g("FRAME_CALLER_HDR"), f_context: g("FRAME_CONTEXT"), hw: g("FRAME_HEADER_WORDS"),
            empty_context: g("EMPTY_CONTEXT"), nilv: g("NILV"), truev: g("TRUEV"), falsev: g("FALSEV"),
            op_add: g("OP_ADD"), op_notnil: g("OP_NOTNIL"), op_value: g("OP_VALUE"),
            w_nfloats: g("W_NFLOATS"),
            w_resume: g("W_RESUME"), w_ncross: g("W_NCROSS"),
            act_prim_first: g("ACT_PRIM_FIRST"), act_prim_last: g("ACT_PRIM_LAST"),
            w_ninline: g("W_NINLINE"), w_ninline_plain: g("W_NINLINE_PLAIN"),
            cls_bytearray: g("CLS_BYTEARRAY"), cls_float: g("CLS_FLOAT"), cls_lpi: g("CLS_LARGEPOSITIVEINTEGER"),
            cls_lni: g("CLS_LARGENEGATIVEINTEGER"), long_bytes_from: g("HDR_LONG_BYTES_FROM"),
            w_nform_size: g("W_NFORM_SIZE"), w_nform_divmod: g("W_NFORM_DIVMOD"), w_nform_atput: g("W_NFORM_ATPUT"),
            w_nspecial_sends: g("W_NSPECIAL_SENDS"),
            special_sel: (0..23).map(|i| g(&format!("SPECIAL_SEL_{i}"))).collect(),
            cls_string: g("CLS_STRING"), cls_symbol: g("CLS_SYMBOL"), char_tag: g("CHAR_TAG"),
            w_nprim: [g("W_NPRIM_BYTEAT"), g("W_NPRIM_SLOTAT"), g("W_NPRIM_BYTESIZE"), g("W_NPRIM_BITAND"),
                      g("W_NPRIM_IDHASH"), g("W_NPRIM_SCALARAT"), g("W_NPRIM_SCALARSIZE")],
            w_nexec_classof: g("W_NEXEC_CLASSOF"),
            w_om_shared: g("W_OM_SHARED"), shared_gc: g("SHARED_GC"), gc_class_table: g("GC_CLASS_TABLE"),
            w_young: g("W_YOUNG"), na_top: g("NA_TOP"), na_end: g("NA_END"), na_fastlimit: g("NA_FASTLIMIT"),
            na_youngmark: g("NA_YOUNGMARK"), na_base: g("NA_STASH_BASE"), na_next: g("NA_STASH_NEXT"),
            na_count: g("NA_STASH_COUNT"), backref_shift: g("BACKREF_WORDS_SHIFT"), max_slots: g("HDR_MAX_SLOTS"),
            closure_home: g("CLOSURE_HOME"), gc_class_formats: g("GC_CLASS_FORMATS"), gc_class_count: g("GC_CLASS_COUNT"),
            class_index_slot: g("CLASS_INDEX_SLOT"), fmt_named_mask: g("FMT_NAMED_MASK"), fmt_kind_shift: g("FMT_KIND_SHIFT"),
            fmt_sealed: g("FMT_SEALED_BIT"), fmt_behaviors: g("FMT_BEHAVIORS_BIT"),
            w_nalloc_closure: g("W_NALLOC_CLOSURE"), w_nalloc_basicnew: g("W_NALLOC_BASICNEW"),
            w_nalloc_basicnewn: g("W_NALLOC_BASICNEWN"),
            method_literals: g("METHOD_LITERALS"), method_flags: g("METHOD_FLAGS"), mflag_needs_home: g("MFLAG_NEEDS_HOME"),
            flags: 0,
            m,
        };
        match missing.into_inner() {
            Some(n) => Err(format!("the facts have no constant {n}")),
            None => Ok(k),
        }
    }
    fn raw(&self, n: &str) -> u64 { *self.m.get(n).unwrap_or(&0) }
}

/// The facts' format version this library reads (`kajo-facts <n>`, the
/// text's first line; Sources/KajoAOT/Lowering.swift writes it).
/// 2 since the iPhone's speed on `walk`, part 2 (docs/modules/
/// iphone-walk.md): the activation primitives' range, and the code expects
/// the interface's slot 14 (VT_PRIM) of a VM of interface version 3.
/// 3 since inlined sends, part 1b: a method may carry the callees a worker
/// guessed for its plain sends (`inline`, `ilits`, `iins`, `iend`), and the
/// constants `W_NINLINE` and `W_NINLINE_PLAIN`; inlined code expects the
/// interface's slot 15 (VT_INLINE_OUT) of interface version 5.
/// 4 since inlined sends, part 2: the constants `CLS_BYTEARRAY`, `CLS_FLOAT`,
/// `CLS_LARGEPOSITIVEINTEGER`, `CLS_LARGENEGATIVEINTEGER`,
/// `HDR_LONG_BYTES_FROM`, the worker's words `W_NFORM_SIZE`,
/// `W_NFORM_DIVMOD`, `W_NFORM_ATPUT` and `W_NSPECIAL_SENDS` (interface
/// version 6), and the special selectors' oops `SPECIAL_SEL_0` to `_22`.
/// 5 since inlined sends, part 3, step 2: `CLS_STRING`, `CLS_SYMBOL`,
/// `CHAR_TAG` and the worker's words `W_NPRIM_*` and `W_NEXEC_CLASSOF`
/// (interface version 7). 6 since step 3: `W_OM_SHARED`, `SHARED_GC` and
/// `GC_CLASS_TABLE` (interface version 8). 7 since inlined sends, part 4:
/// a method's `bhome` line (its block literals that need a home) and the
/// constants of interface version 9 (`W_YOUNG`, `NA_*`, the class formats,
/// `W_NALLOC_*`).
pub const FACTS_VERSION: u64 = 7;

/// The facts' text: the layout constants and every method. A text of
/// another version, a line that does not parse and a method without its
/// `end` are refusals with a reason.
pub fn read_facts(text: &str) -> Result<(K, Vec<Method>), String> {
    let mut lines = text.lines();
    let first = lines.next().unwrap_or("");
    match first.strip_prefix("kajo-facts ").and_then(|v| v.parse::<u64>().ok()) {
        Some(v) if v == FACTS_VERSION => {}
        Some(v) => return Err(format!("the facts are version {v}, this library reads {FACTS_VERSION}")),
        None => return Err("the facts do not start with their version line".into()),
    }
    let mut consts = HashMap::new();
    let mut methods = Vec::new();
    let mut cur: Option<Method> = None;
    let mut inl: Option<Method> = None;
    for (at, line) in lines.enumerate() {
        let f: Vec<&str> = line.split(' ').collect();
        // At most 60 bytes of the line, cut at a character's boundary (a
        // cut inside one panicked: part 2b, step 0c).
        let cut = (0..=line.len().min(60)).rev().find(|&i| line.is_char_boundary(i)).unwrap_or(0);
        let bad = || format!("the facts' line {} does not parse: {}", at + 2, &line[..cut]);
        let n = |i: usize| -> Result<i64, String> { f.get(i).and_then(|x| x.parse::<i64>().ok()).ok_or_else(bad) };
        let u = |i: usize| -> Result<u64, String> { f.get(i).and_then(|x| x.parse::<u64>().ok()).ok_or_else(bad) };
        match f[0] {
            "const" => { consts.insert(f.get(1).ok_or_else(bad)?.to_string(), u(2)?); }
            "method" => {
                if cur.is_some() { return Err(format!("the facts' line {}: a method inside a method", at + 2)); }
                cur = Some(Method {
                    oop: u(1)?, flags: n(5)?, selector: u(12)?, inl: vec![],
                    argc: n(2)?, temps: n(3)?, max_stack: n(4)?, primitive: n(6)?, copied: n(7)?, code_len: n(8)?,
                    h0: u(9)?, h1: u(10)?, is_block: f.get(11) == Some(&"1"),
                    name: f.get(13).unwrap_or(&"?").to_string(),
                    lits: vec![], home_lits: vec![], ins: vec![], at: HashMap::new(),
                });
            }
            // Part 1b: a callee a worker guessed, inside its caller's method:
            // inline <oop> <argc> <temps> <maxStack> <flags> <primitive>
            // <codeLength> <selector> <isBlock>, its `ilits`, `iins`, `iend`.
            "inline" => {
                if cur.is_none() || inl.is_some() { return Err(bad()); }
                inl = Some(Method {
                    oop: u(1)?, flags: n(5)?, selector: u(8)?, inl: vec![],
                    argc: n(2)?, temps: n(3)?, max_stack: n(4)?, primitive: n(6)?, copied: 0, code_len: n(7)?,
                    h0: 0, h1: 0, is_block: f.get(9) == Some(&"1"), name: format!("callee{}", u(1)?),
                    lits: vec![], home_lits: vec![], ins: vec![], at: HashMap::new(),
                });
            }
            "bhome" => {
                let m = cur.as_mut().ok_or_else(bad)?;
                for x in &f[1..] { m.home_lits.push(x.parse().map_err(|_| bad())?); }
            }
            "lits" | "ilits" => {
                let m = if f[0] == "lits" { cur.as_mut() } else { inl.as_mut() }.ok_or_else(bad)?;
                for x in &f[1..] { m.lits.push(x.parse().map_err(|_| bad())?); }
            }
            "ins" | "iins" => {
                let ins = Ins {
                    raw: n(1)?, op: op_of(f.get(2).ok_or_else(bad)?), offset: n(3)?, length: n(4)?, a: n(5)?, b: n(6)?,
                    extended: f.get(7) == Some(&"1"), depth: n(8)?, is_jump: f.get(9) == Some(&"1"), special_argc: n(10)?,
                };
                let m = if f[0] == "ins" { cur.as_mut() } else { inl.as_mut() }.ok_or_else(bad)?;
                m.at.insert(ins.offset, m.ins.len());
                m.ins.push(ins);
            }
            "iend" => {
                let c = inl.take().ok_or_else(bad)?;
                cur.as_mut().ok_or_else(bad)?.inl.push(c);
            }
            "end" => {
                if inl.is_some() { return Err(format!("the facts' line {}: a method ends inside a callee", at + 2)); }
                methods.push(cur.take().ok_or_else(bad)?)
            }
            "" => {}
            _ => return Err(bad()),
        }
    }
    if cur.is_some() { return Err("the facts end inside a method (truncated)".into()); }
    Ok((K::new(consts)?, methods))
}

// MARK: the plan (MethodPlan)

struct Plan {
    k: usize,
    m: Method,
    /// Part 1b: the plain sends whose callee is inlined (`LOWER_INLINE`), by
    /// the send's pc: the index of the callee in `m.inl`.
    inline_at: HashMap<i64, usize>,
    hot: Vec<i64>,
    resume: Vec<i64>,
    first_resume: usize,
    /// The pcs a jump goes to.
    jumped_into: BTreeSet<i64>,
}

fn is_float_op(op: Op) -> bool {
    matches!(op, Op::Add | Op::Sub | Op::Mul | Op::Div | Op::Lt | Op::Gt | Op::Le | Op::Ge | Op::Eq | Op::Ne)
}

fn activates(i: &Ins, k: &K) -> bool {
    match i.op {
        Op::Send | Op::SendSuper => true,
        Op::Identical | Op::NotIdentical | Op::IsNil | Op::NotNil | Op::ClassOf => false,
        _ => (i.raw >= k.op_add && i.raw <= k.op_notnil) || i.extended,
    }
}

/// The pcs that get a hot function and the pcs a frame can resume at
/// (MethodPlan's `hot` and `resume`).
fn plan_sets(m: &Method, kk: &K) -> (BTreeSet<i64>, BTreeSet<i64>) {
        let mut hot = BTreeSet::new();
        let mut resume = BTreeSet::new();
        if !m.ins.is_empty() {
            hot.insert(0);
            resume.insert(0);
        }
        for i in m.ins.iter().filter(|i| i.depth >= 0) {
            let next = i.offset + i.length;
            let has_next = m.at.contains_key(&next);
            if i.op == Op::Send && !i.extended && has_next {
                hot.insert(next);
                resume.insert(next);
            }
            if activates(i, kk) && has_next { resume.insert(next); }
            if matches!(i.op, Op::Value | Op::Value1 | Op::Value2) && has_next { hot.insert(next); }
            // Step 2: the code after a special send with no inline path
            // continues in a hot function, not through the cold one's table.
            // Inlined sends, part 3, step 3: after the instructions the VM
            // runs for compiled code and answers "go on", a hot function.
            if kk.flags & LOWER_EXEC_FORMS != 0 && has_next && !i.extended
                && matches!(i.op, Op::PushClosure | Op::PushNewArray) && m.ins[m.at[&next]].depth >= 0 {
                hot.insert(next);
            }
            if kk.flags & LOWER_HOT_SPECIAL != 0 && has_next && !i.extended
                && matches!(i.op, Op::Div | Op::IntDiv | Op::Mod | Op::AtPut | Op::Size)
                && m.ins[m.at[&next]].depth >= 0 {
                hot.insert(next);
            }
            if i.is_jump {
                let t = next + i.a;
                if i.a < 0 && m.at.contains_key(&t) {
                    hot.insert(t);
                    resume.insert(t);
                }
            }
        }
        (hot, resume)
}

/// Why the lowering declines a method (review F3): what it cannot pack or
/// plan is a decline with a reason, as AOT 1 declined, never a
/// failure of the whole module or a word packed wrong. The slow paths'
/// word holds a pc in 24 bits (`wpack`) and a send's word `next << 8`.
pub const CODE_LIMIT: i64 = 1 << 24;

fn decline_reason(m: &Method, kk: &K) -> Option<String> {
    if m.ins.is_empty() && m.primitive == 0 { return Some("no bytecodes".into()); }
    if m.max_stack > 4096 { return Some("stack deeper than 4096".into()); }
    if m.code_len >= CODE_LIMIT || m.code_len < 0 {
        return Some(format!("{} bytes of code, not under 2^24", m.code_len));
    }
    let (hot, resume) = plan_sets(m, kk);
    for pc in hot.iter().chain(resume.iter()) {
        let traced = m.at.get(pc).map(|&ix| m.ins[ix].depth >= 0).unwrap_or(false);
        if !traced { return Some(format!("a resume point at pc {pc} with no traced depth")); }
    }
    None
}

/// Inlined sends, part 1b: why a guessed callee is not inlined, or None
/// when it is eligible (docs/modules/inlined-sends.md, "Part 1b": no
/// primitive, no flags, a method and not a block, at most two arguments and
/// no temp beyond them, at most 16 bytes of bytecode, every instruction one
/// of the forms its body runs inline: pushes, the receiver's slots, the
/// arguments, pops, forward jumps, the inline arithmetic and comparisons,
/// returns).
/// `MethodFlags` unwind, handler, block and needsHome.
pub const INLINE_REFUSED_FLAGS: i64 = 1 | 2 | 4 | 8;

pub fn inline_reason(c: &Method) -> Option<&'static str> {
    if c.primitive != 0 { return Some("primitive"); }
    if c.is_block { return Some("block"); }
    // The unwind, handler, block and needsHome marks refuse; the source
    // map's (16, `MethodFlags.sourceMap`: the last literal is a map the VM
    // never reads) does not, or no method the Smalltalk compiler made would
    // be inlined.
    if c.flags & INLINE_REFUSED_FLAGS != 0 { return Some("flags"); }
    if c.argc > 2 { return Some("arguments"); }
    if c.temps > 0 { return Some("temps"); }
    if c.code_len > 16 || c.ins.is_empty() { return Some("size"); }
    for i in &c.ins {
        if i.extended { return Some("ext"); }
        let why = match i.op {
            Op::PushTemp | Op::StoreTemp => if i.a < 0 || i.a >= c.argc { Some("temps") } else { None },
            Op::PushLit => if i.a < 0 || i.a as usize >= c.lits.len() { Some("literal") } else { None },
            Op::PushSelf | Op::PushIvar | Op::StoreIvar | Op::Pop | Op::Dup | Op::PushNil | Op::PushTrue | Op::PushFalse
            | Op::PushInt | Op::ReturnTop | Op::ReturnSelf => None,
            Op::Jump | Op::JumpIfTrue | Op::JumpIfFalse => if i.a < 0 { Some("backward jump") } else { None },
            Op::Add | Op::Sub | Op::Mul | Op::Lt | Op::Gt | Op::Le | Op::Ge | Op::Eq | Op::Ne | Op::Identical
            | Op::NotIdentical | Op::IsNil | Op::NotNil => None,
            Op::Send => Some("send"),
            Op::SendSuper => Some("super"),
            Op::PushClosure => Some("closure"),
            Op::PushThisContext => Some("thisContext"),
            Op::NonlocalReturn | Op::BlockReturn => Some("non-local return"),
            Op::Div | Op::IntDiv | Op::Mod | Op::At | Op::AtPut | Op::Size | Op::ClassOf | Op::Value | Op::Value1
            | Op::Value2 => Some("special send"),
            _ => Some("other"),
        };
        if why.is_some() { return why; }
    }
    None
}

/// Part 1b: the causes a way out of an inlined body names (VT_INLINE_OUT's
/// last word; the VM counts each).
const OUT_READ: i64 = 1;
const OUT_STORE: i64 = 2;
const OUT_BARRIERS: i64 = 3;
const OUT_CONFLICT: i64 = 4;
const OUT_REMEMBER: i64 = 5;
const OUT_ARITH: i64 = 6;
const OUT_JUMP: i64 = 7;

/// Inlined sends, part 2, step 2: which receivers the VM's fast path takes
/// for a special opcode's selector (`specialFastPath`): 1 numbers (the
/// arithmetic and the comparisons), 2 exactly an Array or a ByteArray
/// (`at:`, `at:put:`, `size`), 3 a BlockClosure (the `value`s); 0 an
/// opcode native code never sends (`==`, `~~`, `class`, `isNil`, `notNil`).
fn special_kind(op: Op) -> i64 {
    match op {
        Op::Add | Op::Sub | Op::Mul | Op::Lt | Op::Gt | Op::Le | Op::Ge | Op::Eq | Op::Div | Op::IntDiv | Op::Mod | Op::Ne => 1,
        Op::At | Op::AtPut | Op::Size => 2,
        Op::Value | Op::Value1 | Op::Value2 => 3,
        _ => 0,
    }
}

impl Plan {
    fn new(k: usize, m: Method, first_resume: usize, kk: &K) -> Plan {
        let (hot, resume) = plan_sets(&m, kk);
        let jumped_into = m.ins.iter().filter(|i| i.is_jump).map(|i| i.offset + i.length + i.a).collect();
        let mut inline_at = HashMap::new();
        if kk.flags & LOWER_INLINE != 0 {
            for i in m.ins.iter().filter(|i| i.op == Op::Send && !i.extended && i.depth >= 0) {
                let Some(&sel) = m.lits.get(i.a as usize) else { continue };
                if let Some(j) = m.inl.iter().position(|c| c.selector == sel && c.argc == i.b && inline_reason(c).is_none()) {
                    inline_at.insert(i.offset, j);
                }
            }
            // Inlined sends, part 2, step 2: a special send native code
            // makes is a site too, keyed by its pc, its selector the facts'.
            if kk.flags & LOWER_SPECIAL_SENDS != 0 {
                for i in m.ins.iter().filter(|i| special_kind(i.op) != 0 && !i.extended && i.depth >= 0) {
                    let idx = i.raw - kk.op_add;
                    let Some(&sel) = (idx >= 0).then(|| kk.special_sel.get(idx as usize)).flatten() else { continue };
                    if sel == 0 { continue; }
                    if let Some(j) = m.inl.iter().position(|c| c.selector as i64 == sel && c.argc == i.special_argc && inline_reason(c).is_none()) {
                        inline_at.insert(i.offset, j);
                    }
                }
            }
        }
        Plan { k, m, inline_at, hot: hot.into_iter().collect(), resume: resume.into_iter().collect(), first_resume, jumped_into }
    }
    fn depth_at(&self, pc: i64) -> Option<i64> {
        let d = self.m.ins[*self.m.at.get(&pc)?].depth;
        if d >= 0 { Some(d) } else { None }
    }
    fn resume_index(&self, pc: i64) -> Option<usize> {
        self.resume.iter().position(|&p| p == pc).map(|i| self.first_resume + i)
    }
    fn is_hot(&self, pc: i64) -> bool { self.hot.contains(&pc) }
    /// Step 2: the float path at `pc`. Some(true) when the operation (an
    /// arithmetic or a comparison) follows, by falling through and with no
    /// jump into it, an instruction that pushed a SmallFloat literal (the
    /// second operand is then known); Some(false) when it follows an
    /// operation given the float path (both operands are tested). The
    /// choice is the bytecode's, so it holds however the code is entered.
    fn float_pc(&self, pc: i64) -> Option<bool> {
        let m = &self.m;
        let i = &m.ins[*m.at.get(&pc)?];
        if !is_float_op(i.op) || i.depth < 2 || i.extended { return None; }
        if self.jumped_into.contains(&pc) { return None; }
        let prev = m.ins.iter().find(|j| j.offset + j.length == pc && j.depth >= 0 && !j.is_jump)?;
        if prev.op == Op::PushLit && !prev.extended && m.lits.get(prev.a as usize).is_some_and(|l| l & 3 == 2) {
            return Some(true);
        }
        if is_float_op(prev.op) && self.float_pc(prev.offset).is_some() { return Some(false); }
        None
    }
    /// The pcs a hot function at `entry` runs (Emitter.region).
    fn region(&self, entry: i64) -> BTreeSet<i64> {
        let mut seen = BTreeSet::new();
        let mut work = vec![entry];
        while let Some(pc) = work.pop() {
            if seen.contains(&pc) { continue; }
            let Some(&ix) = self.m.at.get(&pc) else { continue };
            let i = &self.m.ins[ix];
            if i.depth < 0 { continue; }
            seen.insert(pc);
            let next = pc + i.length;
            match i.op {
                Op::Send if !i.extended => {}
                Op::ReturnTop | Op::ReturnSelf | Op::BlockReturn | Op::NonlocalReturn => {}
                Op::Jump => { if i.a >= 0 { work.push(next + i.a); } }
                Op::JumpIfTrue | Op::JumpIfFalse => {
                    work.push(next);
                    if i.a >= 0 { work.push(next + i.a); }
                }
                _ => work.push(next),
            }
        }
        seen
    }
}

// MARK: the module's functions

struct Shared {
    send_rest: FuncId, poll_send: FuncId, ret_slow: FuncId, overflow: FuncId, block_fallback: FuncId,
    special: FuncId, exec: FuncId, fail: FuncId, poll_jump: FuncId, store_barriers: FuncId,
    store_conflict: FuncId, remember: FuncId,
    /// The size part: the cold functions' send helper (`LOWER_COLD_SEND_HELPER`).
    send: Option<FuncId>,
    /// The iPhone's speed on `walk`, part 2: the primitive methods'
    /// activations' shared half.
    prim: FuncId,
    /// Inlined sends, part 1b: the way out of an inlined body (defined only
    /// with `LOWER_INLINE`, so that `kajo aot`'s objects keep their bytes).
    inline_out: Option<FuncId>,
    /// Inlined sends, part 2b: a special site's slow block under
    /// `LOWER_SPECIAL_SENDS` (defined only with it, so that `kajo aot`'s
    /// objects keep their bytes): the receiver's test and `k_special` or
    /// the send.
    special_send: Option<FuncId>,
}

struct Ids {
    act: Vec<FuncId>,
    hot: Vec<HashMap<i64, FuncId>>,
    cold: Vec<FuncId>,
    sh: Shared,
    resume: DataId,
}

// The interface table's slots (KVT, in the prelude's order).
const VT_POLL_SEND: i64 = 0;
const VT_POLL_JUMP: i64 = 1;
const VT_LOOKUP: i64 = 2;
const VT_INVOKE: i64 = 4;
const VT_SPECIAL: i64 = 5;
const VT_EXEC: i64 = 6;
const VT_RET: i64 = 7;
const VT_FAIL: i64 = 8;
const VT_OVERFLOW: i64 = 9;
const VT_SEND_SLOW: i64 = 10;
const VT_STORE_BARRIERS: i64 = 11;
const VT_STORE_CONFLICT: i64 = 12;
const VT_REMEMBER: i64 = 13;
/// The iPhone's speed on `walk`, part 2: a primitive method's primitive
/// (`nativePrimitive`, Sources/KajoVM/Native/NativeInterface.swift).
const VT_PRIM: i64 = 14;
/// Inlined sends, part 1b: the way out of an inlined body
/// (`nativeInlineOut`, interface version 5): the callee's frame is written,
/// the VM continues it (`nativeContinue`).
const VT_INLINE_OUT: i64 = 15;

/// A slow path's constants in one word: a pc, the depth before, the depth
/// at the continuation, and one small number.
fn wpack(pc: i64, d: i64, dn: i64, x: i64) -> i64 {
    assert!(pc < (1 << 24) && d < (1 << 13) && dn < (1 << 13) && x < (1 << 14) && pc >= 0 && d >= 0 && dn >= 0 && x >= 0);
    pc | d << 24 | dn << 37 | x << 50
}

struct Body<'p> {
    p: &'p Plan,
    region: BTreeSet<i64>,
    blk: HashMap<i64, Block>,
    x: Vec<Variable>,
    is_cold: bool,
}

/// Part 1b: an inlined body's state at its send (`F::inline_body`).
struct InlineBody<'b> {
    i: &'b Ins,
    d: i64,
    cal: &'b Method,
    args: &'b [Variable],
    ops: &'b [Variable],
    next: i64,
}

struct F<'a> {
    b: FunctionBuilder<'a>,
    module: &'a mut dyn Module,
    k: &'a K,
    ids: &'a Ids,
    ksig: &'a Signature,
    cc: CallConv,
    s: Value,
    fp: Value,
    hdr: Value,
    refs: HashMap<u32, FuncRef>,
    csigs: HashMap<(usize, bool), SigRef>,
    ksigref: Option<SigRef>,
}

impl<'a> F<'a> {
    fn c(&mut self, n: i64) -> Value { self.b.ins().iconst(I, n) }
    fn ld(&mut self, base: Value, off: i64) -> Value {
        self.b.ins().load(I, MemFlagsData::trusted(), base, off as i32)
    }
    fn st(&mut self, v: Value, base: Value, off: i64) {
        let p = if base == self.s { STORE_WORKER } else { STORE_FRAME };
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::new(p));
        self.b.ins().store(MemFlagsData::trusted(), v, base, off as i32);
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::default());
    }
    /// A plain store with the store table's purpose `p` (part 4's
    /// allocation stores).
    fn st_p(&mut self, v: Value, base: Value, off: i64, p: u32) {
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::new(p));
        self.b.ins().store(MemFlagsData::trusted(), v, base, off as i32);
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::default());
    }
    fn ld32(&mut self, base: Value, off: i64) -> Value {
        self.b.ins().load(types::I32, MemFlagsData::trusted(), base, off as i32)
    }
    fn fref(&mut self, id: FuncId) -> FuncRef {
        if let Some(r) = self.refs.get(&id.as_u32()) { return *r; }
        let r = self.module.declare_func_in_func(id, self.b.func);
        self.refs.insert(id.as_u32(), r);
        r
    }
    fn csig(&mut self, n: usize, ret: bool) -> SigRef {
        if let Some(r) = self.csigs.get(&(n, ret)) { return *r; }
        let mut sig = Signature::new(self.cc);
        for _ in 0..n { sig.params.push(AbiParam::new(I)); }
        if ret { sig.returns.push(AbiParam::new(I)); }
        let r = self.b.import_signature(sig);
        self.csigs.insert((n, ret), r);
        r
    }
    fn ksr(&mut self) -> SigRef {
        if let Some(r) = self.ksigref { return r; }
        let r = self.b.import_signature(self.ksig.clone());
        self.ksigref = Some(r);
        r
    }
    /// A call of the VM through the interface table (an ordinary call).
    fn vt(&mut self, slot: i64, args: &[Value], ret: bool) -> Value {
        let vt = self.ld(self.s, self.k.w_vt);
        let f = self.ld(vt, slot * 8);
        let sig = self.csig(args.len(), ret);
        let call = self.b.ins().call_indirect(sig, f, args);
        if ret { self.b.inst_results(call)[0] } else { f }
    }
    fn tail(&mut self, id: FuncId, fp: Value, hdr: Value, a: Value, b: Value, c: Value) {
        let r = self.fref(id);
        let s = self.s;
        self.b.ins().return_call(r, &[s, fp, hdr, a, b, c]);
    }
    fn tail_ind(&mut self, f: Value, fp: Value, hdr: Value, a: Value, b: Value, c: Value) {
        let sig = self.ksr();
        let s = self.s;
        self.b.ins().return_call_indirect(sig, f, &[s, fp, hdr, a, b, c]);
    }
    /// KOUT: the function the VM answered, with the registers it left.
    fn kout(&mut self, f: Value) {
        let k = self.k;
        let ofp = self.ld(self.s, k.w_out_fp);
        let ohdr = self.ld(self.s, k.w_out_hdr);
        let ov = self.ld(self.s, k.w_out_v);
        let opc = self.ld(self.s, k.w_out_pc);
        let z = self.c(0);
        self.tail_ind(f, ofp, ohdr, ov, opc, z);
    }
    /// KGO: the answer 1 goes on (the builder is left there); 0 returns to
    /// the driver; a function is tail-called.
    fn kgo(&mut self, f: Value) {
        let cont = self.b.create_block();
        let other = self.b.create_block();
        let out = self.b.create_block();
        let back = self.b.create_block();
        let is1 = self.b.ins().icmp_imm(IntCC::Equal, f, 1);
        self.b.ins().brif(is1, cont, &[], other, &[]);
        self.b.switch_to_block(other);
        self.b.ins().brif(f, out, &[], back, &[]);
        self.b.switch_to_block(back);
        self.b.ins().return_(&[]);
        self.b.switch_to_block(out);
        self.kout(f);
        self.b.switch_to_block(cont);
    }
    /// 0 or 1 returns to the driver; a function is tail-called. Ends the block.
    fn out_or_return(&mut self, f: Value) {
        let out = self.b.create_block();
        let back = self.b.create_block();
        let small = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, f, 2);
        self.b.ins().brif(small, back, &[], out, &[]);
        self.b.switch_to_block(back);
        self.b.ins().return_(&[]);
        self.b.switch_to_block(out);
        self.kout(f);
    }
    fn header(&mut self, o: Value) -> Value {
        let t = self.ld(self.s, self.k.w_table);
        let p = self.b.ins().iadd(t, o);
        self.ld(p, 8)
    }
    fn body_of(&mut self, o: Value) -> Value {
        let t = self.ld(self.s, self.k.w_table);
        let p = self.b.ins().iadd(t, o);
        let st = self.ld(p, 0);
        let h = self.ld(self.s, self.k.w_heap);
        self.b.ins().iadd(h, st)
    }
    fn slot_c(&mut self, o: Value, i: i64) -> Value {
        let p = self.body_of(o);
        self.ld(p, 8 + i * 8)
    }
    fn slot_v(&mut self, o: Value, kv: Value) -> Value {
        let p = self.body_of(o);
        let off = self.b.ins().ishl_imm(kv, 3);
        let q = self.b.ins().iadd(p, off);
        self.ld(q, 8)
    }
    fn incr(&mut self, off: i64) {
        let v = self.ld(self.s, off);
        let v1 = self.b.ins().iadd_imm(v, 1);
        self.st(v1, self.s, off);
    }
    fn due(&mut self) -> Value {
        let k = self.k;
        let c = self.ld(self.s, k.w_countdown);
        let c1 = self.b.ins().iadd_imm(c, -1);
        self.st(c1, self.s, k.w_countdown);
        let fptr = self.ld(self.s, k.w_flag);
        let fl = self.ld32(fptr, 0);
        let z = self.b.ins().icmp_imm(IntCC::Equal, c1, 0);
        let nz = self.b.ins().icmp_imm(IntCC::NotEqual, fl, 0);
        self.b.ins().bor(z, nz)
    }
    fn classof(&mut self, v: Value) -> Value {
        let k = self.k;
        let intb = self.b.create_block();
        let chk = self.b.create_block();
        let ptr = self.b.create_block();
        let imm = self.b.create_block();
        let done = self.b.create_block();
        self.b.append_block_param(done, I);
        let t = self.b.ins().band_imm(v, 1);
        self.b.ins().brif(t, intb, &[], chk, &[]);
        self.b.switch_to_block(intb);
        let ci = self.c(k.cls_smallint);
        self.b.ins().jump(done, &[ci.into()]);
        self.b.switch_to_block(chk);
        let t2 = self.b.ins().band_imm(v, k.tag_mask);
        self.b.ins().brif(t2, imm, &[], ptr, &[]);
        self.b.switch_to_block(ptr);
        let h = self.header(v);
        let cp = self.b.ins().band_imm(h, k.class_mask);
        self.b.ins().jump(done, &[cp.into()]);
        self.b.switch_to_block(imm);
        let t3 = self.b.ins().band_imm(v, 2);
        let sf = self.c(k.cls_smallfloat);
        let ch = self.c(k.cls_character);
        let cm = self.b.ins().select(t3, sf, ch);
        self.b.ins().jump(done, &[cm.into()]);
        self.b.switch_to_block(done);
        self.b.block_params(done)[0]
    }
    // MARK: step 2's float path (smallFloatArith in ObjectModel/Numbers.swift)

    /// A SmallFloat's double (`SmallFloat.decode`).
    fn float_decode(&mut self, v: Value) -> Value {
        let x = self.b.ins().ushr_imm(v, 2);
        let small = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, x, 1);
        let xo = self.b.ins().iadd_imm(x, 768i64 << 53);
        let r = self.b.ins().select(small, x, xo);
        let bits = self.b.ins().rotr_imm(r, 1);
        self.b.ins().bitcast(types::F64, MemFlagsData::new(), bits)
    }
    /// A double as a SmallFloat (`SmallFloat.encode`): whether it fits,
    /// and the encoding.
    fn float_encode(&mut self, r: Value) -> (Value, Value) {
        let bits = self.b.ins().bitcast(I, MemFlagsData::new(), r);
        let rr = self.b.ins().rotl_imm(bits, 1);
        let x = self.b.ins().iadd_imm(rr, -(768i64 << 53));
        let x4 = self.b.ins().ishl_imm(x, 2);
        let e1 = self.b.ins().bor_imm(x4, 2);
        if self.k.flags & LOWER_BROKEN_FLOAT_NO_FIT != 0 {
            let t = self.c(1);
            return (t, e1);
        }
        let x2 = self.b.ins().iadd_imm(x, -2);
        let in1 = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, x2, (1i64 << 62) - 2);
        let rr4 = self.b.ins().ishl_imm(rr, 2);
        let e2 = self.b.ins().bor_imm(rr4, 2);
        let in2 = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, rr, 1);
        let fits = self.b.ins().bor(in1, in2);
        let enc = self.b.ins().select(in1, e1, e2);
        (fits, enc)
    }
    /// An operand as a double: a SmallFloat decoded, a SmallInteger
    /// converted (as `Double(_:)` does), anything else `slow`.
    fn to_f64(&mut self, v: Value, slow: Block) -> Value {
        if self.k.flags & LOWER_BROKEN_FLOAT_NO_TAG != 0 { return self.float_decode(v); }
        let join = self.b.create_block();
        self.b.append_block_param(join, types::F64);
        let fb = self.b.create_block();
        let ib = self.b.create_block();
        let t = self.b.ins().band_imm(v, 3);
        let isf = self.b.ins().icmp_imm(IntCC::Equal, t, 2);
        self.b.ins().brif(isf, fb, &[], ib, &[]);
        self.b.switch_to_block(ib);
        let iv = self.b.ins().band_imm(v, 1);
        self.guard(iv, slow);
        let sv = self.b.ins().sshr_imm(v, 1);
        let c = self.b.ins().fcvt_from_sint(types::F64, sv);
        self.b.ins().jump(join, &[c.into()]);
        self.b.switch_to_block(fb);
        let dd = self.float_decode(v);
        self.b.ins().jump(join, &[dd.into()]);
        self.b.switch_to_block(join);
        self.b.block_params(join)[0]
    }
    /// Step 2: the instruction at `next` is a conditional jump the
    /// comparison before it can branch for (the jump's own block stays, for
    /// the ways into it other than falling through).
    fn fusible(&self, bd: &Body, next: i64, d: i64) -> bool {
        if self.k.flags & LOWER_FUSE_COMPARE == 0 { return false; }
        let p = bd.p;
        let Some(&ix) = p.m.at.get(&next) else { return false };
        let nx = &p.m.ins[ix];
        matches!(nx.op, Op::JumpIfTrue | Op::JumpIfFalse) && !nx.extended && nx.depth == d - 1
            && bd.blk.contains_key(&(next + nx.length))
    }
    /// The conditional jump at `next`, taken by the comparison's own
    /// branch on `c` (true: the left operand compared true). Ends the block.
    fn branch_for(&mut self, bd: &Body, next: i64, d: i64, c: Value) {
        let nx = &bd.p.m.ins[bd.p.m.at[&next]];
        let tk = self.b.create_block();
        let nt = self.b.create_block();
        if nx.op == Op::JumpIfTrue { self.b.ins().brif(c, tk, &[], nt, &[]); } else { self.b.ins().brif(c, nt, &[], tk, &[]); }
        let tg = next + nx.length + nx.a;
        self.b.switch_to_block(tk);
        if nx.a < 0 { self.poll(bd, tg, d - 2); }
        self.go_to(bd, tg, d - 2, nx.a < 0);
        self.b.switch_to_block(nt);
        let after = next + nx.length;
        self.b.ins().jump(bd.blk[&after], &[]);
    }

    fn cold(&mut self) -> Block {
        let x = self.b.create_block();
        self.b.set_cold_block(x);
        x
    }
    /// Goes on when `ok` is not 0, else to `slow`.
    fn guard(&mut self, ok: Value, slow: Block) {
        let nb = self.b.create_block();
        self.b.ins().brif(ok, nb, &[], slow, &[]);
        self.b.switch_to_block(nb);
    }
    fn guard_not(&mut self, bad: Value, slow: Block) {
        let nb = self.b.create_block();
        self.b.ins().brif(bad, slow, &[], nb, &[]);
        self.b.switch_to_block(nb);
    }
    /// Emits `slow`'s body (it must end the block) and comes back. Called
    /// right after the first guard to it, while the current block is empty.
    fn in_cold(&mut self, slow: Block, f: impl FnOnce(&mut Self)) {
        let cur = self.b.current_block().unwrap();
        self.b.switch_to_block(slow);
        f(self);
        self.b.switch_to_block(cur);
    }

    // MARK: a method's code

    fn x(&mut self, bd: &Body, i: i64) -> Value { self.b.use_var(bd.x[i as usize]) }
    fn setx(&mut self, bd: &Body, i: i64, v: Value) { self.b.def_var(bd.x[i as usize], v); }
    fn flush(&mut self, bd: &Body, d: i64) {
        for i in 0..d {
            let v = self.x(bd, i);
            self.st(v, self.hdr, (self.k.hw + i) * 8);
        }
    }
    /// The address of the function that continues `p` at `pc`.
    fn cont_addr(&mut self, p: &Plan, pc: i64) -> Value {
        let id = if p.is_hot(pc) { self.ids.hot[p.k][&pc] } else { self.ids.cold[p.k] };
        let r = self.fref(id);
        self.b.ins().func_addr(I, r)
    }
    /// Continue at `pc` with `d` operands in locals (FunctionBody.goTo). A
    /// backward jump out of the cold function goes to the hot one.
    fn go_to(&mut self, bd: &Body, pc: i64, d: i64, backward: bool) {
        let p = bd.p;
        let leave = bd.is_cold && backward && p.is_hot(pc);
        if bd.region.contains(&pc) && !leave {
            self.b.ins().jump(bd.blk[&pc], &[]);
            return;
        }
        self.flush(bd, d);
        let pcv = self.c(pc);
        let z = self.c(0);
        if p.is_hot(pc) {
            let top = if d > 0 { self.x(bd, d - 1) } else { z };
            self.tail(self.ids.hot[p.k][&pc], self.fp, self.hdr, top, pcv, z);
        } else {
            self.tail(self.ids.cold[p.k], self.fp, self.hdr, z, pcv, z);
        }
    }
    /// A special send's slow path. Ends the block.
    fn special(&mut self, bd: &Body, i: &Ins, d: i64) {
        let next = i.offset + i.length;
        let dn = bd.p.depth_at(next).unwrap_or(0);
        if self.k.flags & LOWER_BROKEN_WRONG_FLUSH != 0 {
            let seven = self.c(7 << 1 | 1);
            for j in 0..d { self.st(seven, self.hdr, (self.k.hw + j) * 8); }
        } else {
            self.flush(bd, d);
        }
        let w = self.c(wpack(next, d, dn, (i.raw - self.k.op_add) << 8 | i.special_argc));
        let cont = self.cont_addr(bd.p, next);
        let z = self.c(0);
        self.tail(self.ids.sh.special, self.fp, self.hdr, w, cont, z);
    }
    /// Inlined sends, part 2, step 2: a special send's slow path. Under
    /// `LOWER_SPECIAL_SENDS` the receivers the VM's fast path takes for the
    /// selector (`specialFastPath`: a number for the arithmetic and the
    /// comparisons, exactly an Array or a ByteArray for `at:`, `at:put:`
    /// and `size`, a BlockClosure for the `value`s) go to `k_special` as
    /// before, and every other receiver is sent the special selector here
    /// (`special_send`). Without the flag, for an opcode that never sends,
    /// an extended one, one with no selector in the facts or no resume
    /// point after it: `k_special`. Ends the block.
    fn special_slow(&mut self, bd: &Body, i: &Ins, d: i64) {
        let k = self.k;
        let idx = i.raw - k.op_add;
        let kind = special_kind(i.op);
        let next = i.offset + i.length;
        let sel = if idx >= 0 && (idx as usize) < k.special_sel.len() { k.special_sel[idx as usize] } else { 0 };
        if k.flags & LOWER_SPECIAL_SENDS == 0 || kind == 0 || i.extended || sel == 0 || bd.p.resume_index(next).is_none() {
            self.special(bd, i, d);
            return;
        }
        // Inlined sends, part 2b: a site with no inlined callee is one tail
        // call of `k_special_send` (the shape `k_special`'s call has), so
        // the send's code is in no method's function (step 1 of part 2b in
        // docs/modules/inlined-sends.md: the whole send in every slow block
        // cost the hot path register copies and a frame). A site with a
        // guessed callee to inline keeps the send here.
        if let Some(id) = self.ids.sh.special_send {
            if i.length == 1 && !bd.p.inline_at.contains_key(&i.offset) {
                let n = k.special_sel.len() as i64;
                let si = if k.flags & LOWER_BROKEN_SEND_WRONG_SELECTOR != 0 { (idx + 1) % n } else { idx };
                let s = k.special_sel[si as usize];
                let ri = bd.p.resume_index(next).unwrap_or(0) as i64;
                assert!(s > 0 && s < 1 << 32 && ri < 1 << 22 && kind < 4, "a special site's word");
                let dn = bd.p.depth_at(next).unwrap_or(0);
                self.flush(bd, d);
                let w = self.c(wpack(next, d, dn, idx << 8 | i.special_argc));
                let cont = self.cont_addr(bd.p, next);
                let cv = self.c(s | ri << 32 | kind << 56);
                self.tail(id, self.fp, self.hdr, w, cont, cv);
                return;
            }
        }
        let rcv = self.x(bd, d - 1 - i.special_argc);
        let vmb = self.b.create_block();
        let sendb = self.b.create_block();
        let obj = self.b.create_block();
        if kind == 1 {
            // `numeric` (Special.swift): a SmallInteger, a SmallFloat, or a
            // Float or LargeInteger object.
            let si = self.b.ins().band_imm(rcv, 1);
            let other = self.b.create_block();
            let to = if k.flags & LOWER_BROKEN_SEND_NUMBER != 0 { sendb } else { vmb };
            self.b.ins().brif(si, to, &[], other, &[]);
            self.b.switch_to_block(other);
            let low = self.b.ins().band_imm(rcv, 3);
            let sf = self.b.ins().icmp_imm(IntCC::Equal, low, 2);
            let other2 = self.b.create_block();
            self.b.ins().brif(sf, vmb, &[], other2, &[]);
            self.b.switch_to_block(other2);
        }
        let t = self.b.ins().band_imm(rcv, k.tag_mask);
        self.b.ins().brif(t, sendb, &[], obj, &[]);
        self.b.switch_to_block(obj);
        let h = self.header(rcv);
        let cls = self.b.ins().band_imm(h, k.class_mask);
        let takes = match kind {
            1 => {
                let a = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_float);
                let b = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_lpi);
                let c = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_lni);
                let ab = self.b.ins().bor(a, b);
                self.b.ins().bor(ab, c)
            }
            2 => {
                let a = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_array);
                let b = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_bytearray);
                self.b.ins().bor(a, b)
            }
            _ => self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_blockclosure),
        };
        self.b.ins().brif(takes, vmb, &[], sendb, &[]);
        self.b.switch_to_block(vmb);
        self.special(bd, i, d);
        self.b.switch_to_block(sendb);
        self.special_send(bd, i, d, idx);
    }

    /// The special send at `i` made as a plain send of its selector
    /// (`SPECIAL_SEL_<idx>`) with the opcode's argument count and length:
    /// the poll, the count, the probe, the native activation or the slow
    /// ways (step 2's table in docs/modules/inlined-sends.md), and at an
    /// inlined site an eligible guessed callee's body. Counts
    /// `W_NSPECIAL_SENDS`. Ends the block.
    fn special_send(&mut self, bd: &Body, i: &Ins, d: i64, idx: i64) {
        let k = self.k;
        let n = k.special_sel.len() as i64;
        let si = if k.flags & LOWER_BROKEN_SEND_WRONG_SELECTOR != 0 { (idx + 1) % n } else { idx };
        let sel = k.special_sel[si as usize];
        let mut s = i.clone();
        s.op = Op::Send;
        // The broken variant: one argument fewer (the receiver read from
        // the argument's slot).
        s.b = if k.flags & LOWER_BROKEN_SEND_WRONG_ARGC != 0 && i.special_argc > 0 { i.special_argc - 1 } else { i.special_argc };
        self.incr(k.w_nspecial_sends);
        self.send_sel(bd, &s, d, sel);
    }

    /// The VM runs the instruction. Ends the block.
    fn exec(&mut self, bd: &Body, i: &Ins, d: i64) {
        let next = i.offset + i.length;
        let dn = bd.p.depth_at(next).unwrap_or(0);
        self.flush(bd, d);
        let w = self.c(wpack(i.offset, d, dn, i.length));
        let cont = self.cont_addr(bd.p, next);
        let z = self.c(0);
        self.tail(self.ids.sh.exec, self.fp, self.hdr, w, cont, z);
    }
    fn fail(&mut self, bd: &Body, next: i64, d: i64, kind_len: i64, value: Value) {
        self.flush(bd, d);
        let w = self.c(wpack(next, d, 0, kind_len));
        let z = self.c(0);
        self.tail(self.ids.sh.fail, self.fp, self.hdr, w, value, z);
    }
    fn poll(&mut self, bd: &Body, target: i64, d: i64) {
        let due = self.due();
        let slow = self.cold();
        self.guard_not(due, slow);
        self.in_cold(slow, |me| {
            if me.k.flags & LOWER_BROKEN_NO_FLUSH_AT_POLL == 0 { me.flush(bd, d); }
            let w = me.c(wpack(target, d, d, 0));
            let cont = me.cont_addr(bd.p, target);
            let z = me.c(0);
            me.tail(me.ids.sh.poll_jump, me.fp, me.hdr, w, cont, z);
        });
    }
    /// A pointer with a slot `n` that is not bytes (and not read-only when
    /// `store`), or `slow`, whose body `f` emits.
    fn slot_guard(&mut self, o: Value, n: i64, store: bool, slow: Block, f: impl FnOnce(&mut Self)) {
        let k = self.k;
        let t = self.b.ins().band_imm(o, k.tag_mask);
        self.guard_not(t, slow);
        self.in_cold(slow, f);
        let h = self.header(o);
        let bad = self.b.ins().band_imm(h, if store { k.bytes_bit | k.readonly_bit } else { k.bytes_bit });
        self.guard_not(bad, slow);
        let cm = self.b.ins().band_imm(h, k.count_mask);
        let cnt = self.b.ins().ushr_imm(cm, k.count_shift);
        let ok = self.b.ins().icmp_imm(IntCC::UnsignedGreaterThan, cnt, n);
        self.guard(ok, slow);
    }
    /// storeWithBarrier restated (the prelude's k_store), the three slow
    /// halves as tail calls that continue at `next`.
    fn store(&mut self, bd: &Body, o: Value, slot: i64, v: Value, site: i64, next: i64) {
        let k = self.k;
        let dn = bd.p.depth_at(next).unwrap_or(0);
        let w = wpack(next, slot, dn, site);
        let fptr = self.ld(self.s, k.w_flag);
        let bw = self.ld32(fptr, 4 * k.flag_barrier_word);
        let sb = self.cold();
        self.guard_not(bw, sb);
        self.in_cold(sb, |me| {
            me.flush(bd, dn);
            let wv = me.c(w);
            me.tail(me.ids.sh.store_barriers, me.fp, me.hdr, o, v, wv);
        });
        let table = self.ld(self.s, k.w_table);
        let sw = self.b.ins().iadd(table, o);
        let e1 = self.ld(sw, 0);
        let heap = self.ld(self.s, k.w_heap);
        let body = self.b.ins().iadd(heap, e1);
        let addr = self.b.ins().iadd_imm(body, 8 + slot * 8);
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::new(STORE_HEAP));
        if k.flags & LOWER_BROKEN_PLAIN_STORE != 0 {
            self.b.ins().store(MemFlagsData::trusted(), v, addr, 0);
        } else {
            self.b.ins().atomic_store(MemFlagsData::trusted(), v, addr);
        }
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::default());
        let e2 = self.b.ins().atomic_load(I, MemFlagsData::trusted(), sw);
        let sc = self.cold();
        if k.flags & LOWER_BROKEN_NO_CONFLICT != 0 {
            // Part 5's broken variant: the check left out; the cold block
            // is left empty and unreachable.
            let _ = e2;
            self.in_cold(sc, |me| { me.b.ins().trap(cranelift_codegen::ir::TrapCode::unwrap_user(3)); });
        } else if k.flags & LOWER_SPLIT_STORE_CHECK != 0 {
            // Step 2: the two tests as two branches (a joined condition is
            // two `cset`, an `orr` and a `tst` in Cranelift's code).
            let rel = self.b.ins().band_imm(e1, k.relocating_bit);
            self.guard_not(rel, sc);
            self.in_cold(sc, |me| {
                me.flush(bd, dn);
                let wv = me.c(w);
                me.tail(me.ids.sh.store_conflict, me.fp, me.hdr, o, v, wv);
            });
            let ne = self.b.ins().icmp(IntCC::NotEqual, e2, e1);
            self.guard_not(ne, sc);
        } else {
            let ne = self.b.ins().icmp(IntCC::NotEqual, e2, e1);
            let rel = self.b.ins().band_imm(e1, k.relocating_bit);
            let relnz = self.b.ins().icmp_imm(IntCC::NotEqual, rel, 0);
            let bad = self.b.ins().bor(ne, relnz);
            self.guard_not(bad, sc);
            self.in_cold(sc, |me| {
                me.flush(bd, dn);
                let wv = me.c(w);
                me.tail(me.ids.sh.store_conflict, me.fp, me.hdr, o, v, wv);
            });
        }
        // The young barrier.
        let after = self.b.create_block();
        let refb = self.b.create_block();
        let youngb = self.b.create_block();
        let rm = self.cold();
        let t = self.b.ins().band_imm(v, k.tag_mask);
        self.b.ins().brif(t, after, &[], refb, &[]);
        self.b.switch_to_block(refb);
        let hv = self.header(v);
        let y = self.b.ins().band_imm(hv, k.young_bit);
        self.b.ins().brif(y, youngb, &[], after, &[]);
        self.b.switch_to_block(youngb);
        let ho = self.header(o);
        let xr = self.b.ins().bxor(ho, hv);
        let m = self.b.ins().band_imm(xr, k.nursery_mask);
        self.b.ins().brif(m, rm, &[], after, &[]);
        self.b.switch_to_block(rm);
        if k.flags & LOWER_BROKEN_NO_REMEMBER != 0 {
            self.b.ins().jump(after, &[]);
        } else {
            self.flush(bd, dn);
            let wv = self.c(w);
            self.tail(self.ids.sh.remember, self.fp, self.hdr, o, hv, wv);
        }
        self.b.switch_to_block(after);
    }
    /// A return (FunctionBody.ret, by lookup). Ends the block.
    fn ret(&mut self, bd: &Body, v: Value, d: i64, next: i64) {
        let k = self.k;
        let slow = self.cold();
        let cw = self.ld(self.hdr, k.f_context * 8);
        let empty = self.b.ins().icmp_imm(IntCC::Equal, cw, k.empty_context);
        self.guard(empty, slow);
        self.in_cold(slow, |me| {
            me.flush(bd, d);
            let nv = me.c(next);
            let dv = me.c(d);
            me.tail(me.ids.sh.ret_slow, me.fp, me.hdr, v, nv, dv);
        });
        let base = self.ld(self.s, k.w_stackbase);
        let chx = self.ld(self.hdr, k.f_caller_hdr * 8);
        let chi = self.b.ins().sshr_imm(chx, 1);
        let cho = self.b.ins().ishl_imm(chi, 3);
        let ch = self.b.ins().iadd(base, cho);
        let ntab = self.ld(self.s, k.w_ntab);
        let cm = self.ld(ch, k.f_method * 8);
        let line = self.b.ins().iadd(ntab, cm);
        let g = self.ld(line, 8);
        self.guard(g, slow);
        let rx = self.ld(g, 32);
        if k.flags & LOWER_COUNT_UNIT_RETURNS != 0 {
            let u = self.ld(g, GROUP_UNIT);
            let ne = self.b.ins().icmp_imm(IntCC::NotEqual, u, k.raw("UNIT") as i64);
            let one = self.b.ins().uextend(I, ne);
            let c = self.ld(self.s, k.w_ncross);
            let c1 = self.b.ins().iadd(c, one);
            self.st(c1, self.s, k.w_ncross);
        }
        let cpx = self.ld(self.hdr, k.f_caller_pc * 8);
        let cpc = self.b.ins().sshr_imm(cpx, 1);
        let cpo = self.b.ins().ishl_imm(cpc, 2);
        let rxa = self.b.ins().iadd(rx, cpo);
        let i32v = self.ld32(rxa, 0);
        let iv = self.b.ins().sextend(I, i32v);
        let neg = self.b.ins().icmp_imm(IntCC::SignedLessThan, iv, 0);
        self.guard_not(neg, slow);
        let cfx = self.ld(self.hdr, k.f_caller_fp * 8);
        let cfi = self.b.ins().sshr_imm(cfx, 1);
        let cfo = self.b.ins().ishl_imm(cfi, 3);
        let cf = self.b.ins().iadd(base, cfo);
        self.st(v, self.fp, 0);
        self.incr(k.w_nreturns);
        let (f, pc) = self.resume_entry(iv);
        let z = self.c(0);
        self.tail_ind(f, cf, ch, v, pc, z);
    }
    /// The resume table's entry `index`: its function and pc. The native
    /// tier's core, part 2: the one resume table of the process, its address
    /// one load from the worker's state (`W_RESUME`, part 1's position 3), so
    /// a callee in one unit returns into a caller in another; `index` is an
    /// index of that table (the unit's range starts at the facts'
    /// `RESUME_BASE`).
    fn resume_entry(&mut self, index: Value) -> (Value, Value) {
        let tab = self.ld(self.s, self.k.w_resume);
        let off = self.b.ins().ishl_imm(index, 4);
        let e = self.b.ins().iadd(tab, off);
        let f = self.ld(e, 0);
        let pc32 = self.ld32(e, 8);
        let pc = self.b.ins().uextend(I, pc32);
        (f, pc)
    }
    /// A send (FunctionBody.send, inline). Ends the block.
    fn send(&mut self, bd: &Body, i: &Ins, d: i64) {
        let sel = bd.p.m.lits[i.a as usize] as i64;
        self.send_sel(bd, i, d, sel);
    }

    /// The send of `sel` with `i.b` arguments, `i.length` bytes long, at
    /// `i.offset` (inlined sends, part 2: a special send made here passes
    /// its selector's oop and an instruction of its own). Ends the block.
    fn send_sel(&mut self, bd: &Body, i: &Ins, d: i64, sel: i64) {
        let k = self.k;
        let p = bd.p;
        let next = i.offset + i.length;
        let argc = i.b;
        let ri = p.resume_index(next).unwrap_or(0) as i64;
        // `k_prim` keeps a primitive's number above bit 54 of this word.
        assert!(ri < 1 << 22, "a resume index past the one resume table");
        let bw = next << 8 | i.length;
        let cw = ri << 32 | d << 8 | argc;
        self.flush(bd, d);
        if bd.is_cold {
            if let Some(helper) = self.ids.sh.send {
                let (a, b, c) = (self.c(sel), self.c(bw), self.c(cw));
                self.tail(helper, self.fp, self.hdr, a, b, c);
                return;
            }
        }
        let due = self.due();
        let pollb = self.cold();
        self.guard_not(due, pollb);
        self.in_cold(pollb, |me| {
            let (a, b, c) = (me.c(sel), me.c(bw), me.c(cw));
            me.tail(me.ids.sh.poll_send, me.fp, me.hdr, a, b, c);
        });
        if k.flags & LOWER_BROKEN_NO_SEND_COUNT == 0 { self.incr(k.w_sends); }
        let rcv = self.x(bd, d - 1 - argc);
        let cls = self.classof(rcv);
        let cache = self.ld(self.s, k.w_cache);
        let mixed = self.b.ins().bxor_imm(cls, sel >> 4);
        let idx = self.b.ins().band_imm(mixed, k.cache_entries - 1);
        let off = self.b.ins().imul_imm(idx, k.cache_stride);
        let e = self.b.ins().iadd(cache, off);
        let ecls = self.ld(e, k.cache_cls);
        let esel = self.ld(e, k.cache_sel);
        let c1 = self.b.ins().icmp(IntCC::Equal, ecls, cls);
        let c2 = self.b.ins().icmp_imm(IntCC::Equal, esel, sel);
        let hit = self.b.ins().band(c1, c2);
        let rest = self.cold();
        // Inlined sends, part 1b: at an inlined site a miss is a send that
        // took the plain way too (counted).
        let inlined = if bd.is_cold && self.ids.sh.send.is_some() { None } else { p.inline_at.get(&i.offset).map(|&j| &p.m.inl[j]) };
        if inlined.is_some() {
            let miss = self.cold();
            self.guard(hit, miss);
            self.in_cold(miss, |me| {
                me.incr(k.w_ninline_plain);
                let (a, b, c) = (me.c(sel), me.c(bw), me.c(cw));
                me.tail(me.ids.sh.send_rest, me.fp, me.hdr, a, b, c);
            });
        } else {
            self.guard(hit, rest);
        }
        self.in_cold(rest, |me| {
            let (a, b, c) = (me.c(sel), me.c(bw), me.c(cw));
            me.tail(me.ids.sh.send_rest, me.fp, me.hdr, a, b, c);
        });
        let m = self.ld(e, k.cache_method);
        // Inlined sends, part 1b: the method found is the callee compiled in
        // and its frame would fit: its body, here; else the plain send.
        let mut body = None;
        if let Some(cal) = inlined {
            let is = if k.flags & LOWER_BROKEN_INLINE_NO_COMPARE != 0 { self.c(1) } else { self.b.ins().icmp_imm(IntCC::Equal, m, cal.oop as i64) };
            let roomb = self.b.create_block();
            let inl = self.b.create_block();
            let plain = self.b.create_block();
            self.b.ins().brif(is, roomb, &[], plain, &[]);
            self.b.switch_to_block(roomb);
            if k.flags & LOWER_BROKEN_INLINE_NO_ROOM != 0 {
                self.b.ins().jump(inl, &[]);
            } else {
                // The callee's frame would sit at the operands' top (no
                // temps): its header there, its operands above.
                let lim = self.b.ins().iadd_imm(self.hdr, (k.hw + d + k.hw + cal.max_stack) * 8);
                let end = self.ld(self.s, k.w_stackend);
                let room = self.b.ins().icmp(IntCC::UnsignedLessThan, lim, end);
                self.b.ins().brif(room, inl, &[], plain, &[]);
            }
            self.b.switch_to_block(plain);
            self.incr(k.w_ninline_plain);
            body = Some((inl, cal));
        }
        let ntab = self.ld(self.s, k.w_ntab);
        let line = self.b.ins().iadd(ntab, m);
        let act = self.ld(line, 0);
        self.guard(act, rest);
        self.incr(k.w_nsends);
        let rp = self.b.ins().iadd_imm(self.hdr, (k.hw + d - 1 - argc) * 8);
        let c6 = self.c(ri << 32 | bw);
        self.tail_ind(act, rp, self.hdr, self.fp, m, c6);
        if let Some((inl, cal)) = body {
            self.b.switch_to_block(inl);
            self.inline_body(bd, i, d, cal);
        }
    }

    /// Inlined sends, part 1b: the callee `cal`'s body at the plain send `i`
    /// (`d` operands deep, flushed), on values: the receiver and the
    /// arguments are the caller's operands, the callee's operands are
    /// variables of the caller's function. A return tail-calls the caller's
    /// code after the send with the result on top; anything the body's
    /// inline forms do not take writes the callee's frame and leaves
    /// (`inline_out`). No poll, no call and no frame on the way. Ends the
    /// block.
    fn inline_body(&mut self, bd: &Body, i: &Ins, d: i64, cal: &Method) {
        let k = self.k;
        let argc = i.b;
        let next = i.offset + i.length;
        self.incr(k.w_ninline);
        let rcv = self.x(bd, d - 1 - argc);
        let args: Vec<Variable> = (0..cal.argc).map(|_| self.b.declare_var(I)).collect();
        for (j, &a) in args.iter().enumerate() {
            let v = self.x(bd, d - argc + j as i64);
            self.b.def_var(a, v);
        }
        let ops: Vec<Variable> = (0..cal.max_stack.max(1)).map(|_| self.b.declare_var(I)).collect();
        let z = self.c(0);
        for &o in &ops { self.b.def_var(o, z); }
        let mut blk = HashMap::new();
        for c in cal.ins.iter().filter(|c| c.depth >= 0) { blk.insert(c.offset, self.b.create_block()); }
        let Some(&first) = blk.get(&0) else { panic!("an inlined callee with no instruction at pc 0") };
        self.b.ins().jump(first, &[]);
        let ib = InlineBody { i, d, cal, args: &args, ops: &ops, next };
        for c in cal.ins.iter().filter(|c| c.depth >= 0) {
            self.b.switch_to_block(blk[&c.offset]);
            let cn = c.offset + c.length;
            let dc = c.depth;
            let mut ended = false;
            match c.op {
                Op::PushTemp => { let v = self.b.use_var(args[c.a as usize]); self.b.def_var(ops[dc as usize], v); }
                Op::StoreTemp => { let v = self.b.use_var(ops[dc as usize - 1]); self.b.def_var(args[c.a as usize], v); }
                Op::PushLit => { let v = self.c(cal.lits[c.a as usize] as i64); self.b.def_var(ops[dc as usize], v); }
                Op::PushSelf => { self.b.def_var(ops[dc as usize], rcv); }
                Op::PushNil => { let v = self.c(k.nilv); self.b.def_var(ops[dc as usize], v); }
                Op::PushTrue => { let v = self.c(k.truev); self.b.def_var(ops[dc as usize], v); }
                Op::PushFalse => { let v = self.c(k.falsev); self.b.def_var(ops[dc as usize], v); }
                Op::PushInt => { let v = self.c(c.a << 1 | 1); self.b.def_var(ops[dc as usize], v); }
                Op::Pop => {}
                Op::Dup => { let v = self.b.use_var(ops[dc as usize - 1]); self.b.def_var(ops[dc as usize], v); }
                Op::PushIvar => {
                    let slow = self.cold();
                    self.slot_guard(rcv, c.a, false, slow, |me| me.inline_out(&ib, c.offset, dc, OUT_READ));
                    let v = self.slot_c(rcv, c.a);
                    self.b.def_var(ops[dc as usize], v);
                }
                Op::StoreIvar => {
                    let v = self.b.use_var(ops[dc as usize - 1]);
                    let slow = self.cold();
                    self.slot_guard(rcv, c.a, true, slow, |me| me.inline_out(&ib, c.offset, dc, OUT_STORE));
                    self.inline_store(&ib, rcv, c.a, v, c.offset, dc);
                }
                Op::Add | Op::Sub | Op::Mul => {
                    let a = self.b.use_var(ops[dc as usize - 2]);
                    let b = self.b.use_var(ops[dc as usize - 1]);
                    let both = self.b.ins().band(a, b);
                    let tg = self.b.ins().band_imm(both, 1);
                    let slow = self.cold();
                    self.guard(tg, slow);
                    self.in_cold(slow, |me| me.inline_out(&ib, c.offset, dc, OUT_ARITH));
                    let b1 = self.b.ins().iadd_imm(b, -1);
                    let (rr, of) = match c.op {
                        Op::Add => self.b.ins().sadd_overflow(a, b1),
                        Op::Sub => self.b.ins().ssub_overflow(a, b1),
                        _ => {
                            let a1 = self.b.ins().sshr_imm(a, 1);
                            self.b.ins().smul_overflow(a1, b1)
                        }
                    };
                    self.guard_not(of, slow);
                    let rr = if c.op == Op::Mul { self.b.ins().bor_imm(rr, 1) } else { rr };
                    self.b.def_var(ops[dc as usize - 2], rr);
                }
                Op::Lt | Op::Gt | Op::Le | Op::Ge | Op::Eq | Op::Ne => {
                    let a = self.b.use_var(ops[dc as usize - 2]);
                    let b = self.b.use_var(ops[dc as usize - 1]);
                    let both = self.b.ins().band(a, b);
                    let tg = self.b.ins().band_imm(both, 1);
                    let slow = self.cold();
                    self.guard(tg, slow);
                    self.in_cold(slow, |me| me.inline_out(&ib, c.offset, dc, OUT_ARITH));
                    let cc = match c.op {
                        Op::Lt => IntCC::SignedLessThan, Op::Gt => IntCC::SignedGreaterThan,
                        Op::Le => IntCC::SignedLessThanOrEqual, Op::Ge => IntCC::SignedGreaterThanOrEqual,
                        Op::Eq => IntCC::Equal, _ => IntCC::NotEqual,
                    };
                    let cv = self.b.ins().icmp(cc, a, b);
                    let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                    let rr = self.b.ins().select(cv, tv, fv);
                    self.b.def_var(ops[dc as usize - 2], rr);
                }
                Op::Identical | Op::NotIdentical => {
                    let a = self.b.use_var(ops[dc as usize - 2]);
                    let b = self.b.use_var(ops[dc as usize - 1]);
                    let cv = self.b.ins().icmp(if c.op == Op::Identical { IntCC::Equal } else { IntCC::NotEqual }, a, b);
                    let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                    let rr = self.b.ins().select(cv, tv, fv);
                    self.b.def_var(ops[dc as usize - 2], rr);
                }
                Op::IsNil | Op::NotNil => {
                    let a = self.b.use_var(ops[dc as usize - 1]);
                    let cv = self.b.ins().icmp_imm(if c.op == Op::IsNil { IntCC::Equal } else { IntCC::NotEqual }, a, k.nilv);
                    let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                    let rr = self.b.ins().select(cv, tv, fv);
                    self.b.def_var(ops[dc as usize - 1], rr);
                }
                Op::Jump => {
                    let Some(&tb) = blk.get(&(cn + c.a)) else { panic!("an inlined callee jumps to a pc with no block") };
                    self.b.ins().jump(tb, &[]);
                    ended = true;
                }
                Op::JumpIfTrue | Op::JumpIfFalse => {
                    let (taken, other) = if c.op == Op::JumpIfTrue { (k.truev, k.falsev) } else { (k.falsev, k.truev) };
                    let cv = self.b.use_var(ops[dc as usize - 1]);
                    let (Some(&tb), Some(&nb)) = (blk.get(&(cn + c.a)), blk.get(&cn)) else {
                        panic!("an inlined callee's conditional jump has no block")
                    };
                    let is_taken = self.b.ins().icmp_imm(IntCC::Equal, cv, taken);
                    let notb = self.b.create_block();
                    self.b.ins().brif(is_taken, tb, &[], notb, &[]);
                    self.b.switch_to_block(notb);
                    let is_other = self.b.ins().icmp_imm(IntCC::Equal, cv, other);
                    let slow = self.cold();
                    self.b.ins().brif(is_other, nb, &[], slow, &[]);
                    self.b.switch_to_block(slow);
                    self.inline_out(&ib, c.offset, dc, OUT_JUMP);
                    ended = true;
                }
                Op::ReturnTop | Op::ReturnSelf => {
                    let v = if c.op == Op::ReturnTop { self.b.use_var(ops[dc as usize - 1]) } else { rcv };
                    self.inline_return(bd, &ib, v);
                    ended = true;
                }
                _ => panic!("an inlined callee holds an instruction its body does not run inline"),
            }
            if !ended {
                let Some(&nb) = blk.get(&cn) else { panic!("an inlined callee falls through to a pc with no block") };
                self.b.ins().jump(nb, &[]);
            }
        }
    }

    /// The inlined body's return: the caller's code after the send, the
    /// result on top (in the frame too when the continuation is the cold
    /// function, which reads every operand from the frame).
    fn inline_return(&mut self, bd: &Body, ib: &InlineBody, v: Value) {
        let k = self.k;
        let p = bd.p;
        let dn = ib.d - ib.i.b;
        let pcv = self.c(ib.next);
        let z = self.c(0);
        if p.is_hot(ib.next) {
            self.tail(self.ids.hot[p.k][&ib.next], self.fp, self.hdr, v, pcv, z);
        } else {
            self.st(v, self.hdr, (k.hw + dn - 1) * 8);
            self.tail(self.ids.cold[p.k], self.fp, self.hdr, z, pcv, z);
        }
    }

    /// The way out of an inlined body at the callee's pc `pc`, `dc` operands
    /// deep there: the callee's frame as an activation writes it (its
    /// arguments as they are now, its header: the method, the caller's pc
    /// after the send, fp and header, an empty context; its operands), then
    /// `k_inline_out` with the cause. The VM continues the callee there.
    /// Ends the block.
    fn inline_out(&mut self, ib: &InlineBody, pc: i64, dc: i64, cause: i64) {
        let k = self.k;
        let argc = ib.i.b;
        let fpc = self.b.ins().iadd_imm(self.hdr, (k.hw + ib.d - 1 - argc) * 8);
        let h = self.b.ins().iadd_imm(self.hdr, (k.hw + ib.d) * 8);
        if k.flags & LOWER_BROKEN_INLINE_NO_FRAME == 0 {
            for (j, &a) in ib.args.iter().enumerate() {
                let v = self.b.use_var(a);
                self.st(v, fpc, (1 + j as i64) * 8);
            }
            let method = self.c(ib.cal.oop as i64);
            let after = if k.flags & LOWER_BROKEN_INLINE_WRONG_PC != 0 { ib.i.offset } else { ib.next };
            let cw = self.c(after << 8);
            let me_fp = self.fp;
            frame_header(self, h, method, me_fp, cw);
        }
        for q in 0..dc {
            let v = self.b.use_var(ib.ops[q as usize]);
            self.st(v, h, (k.hw + q) * 8);
        }
        let w = self.c(wpack(pc, dc, 0, cause));
        let z = self.c(0);
        let out = match self.ids.sh.inline_out { Some(o) => o, None => panic!("an inlined body without its way out") };
        self.tail(out, fpc, h, w, z, z);
    }

    /// The inlined body's store into the receiver's slot `slot` (the plain
    /// store's form, `store`): the barrier word, the store, the post-store
    /// check and the young barrier; each slow half is the way out at the
    /// store's own pc, where the VM runs the whole store again with its own
    /// barriers (a store done twice with one value).
    fn inline_store(&mut self, ib: &InlineBody, o: Value, slot: i64, v: Value, pc: i64, dc: i64) {
        let k = self.k;
        let fptr = self.ld(self.s, k.w_flag);
        let bw = self.ld32(fptr, 4 * k.flag_barrier_word);
        let sb = self.cold();
        self.guard_not(bw, sb);
        self.in_cold(sb, |me| me.inline_out(ib, pc, dc, OUT_BARRIERS));
        let table = self.ld(self.s, k.w_table);
        let sw = self.b.ins().iadd(table, o);
        let e1 = self.ld(sw, 0);
        let heap = self.ld(self.s, k.w_heap);
        let body = self.b.ins().iadd(heap, e1);
        let addr = self.b.ins().iadd_imm(body, 8 + slot * 8);
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::new(STORE_HEAP));
        if k.flags & LOWER_BROKEN_FORM_PLAIN_STORE != 0 {
            self.b.ins().store(MemFlagsData::trusted(), v, addr, 0);
        } else {
            self.b.ins().atomic_store(MemFlagsData::trusted(), v, addr);
        }
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::default());
        let e2 = self.b.ins().atomic_load(I, MemFlagsData::trusted(), sw);
        let ne = self.b.ins().icmp(IntCC::NotEqual, e2, e1);
        let rel = self.b.ins().band_imm(e1, k.relocating_bit);
        let relnz = self.b.ins().icmp_imm(IntCC::NotEqual, rel, 0);
        let bad = self.b.ins().bor(ne, relnz);
        let sc = self.cold();
        self.guard_not(bad, sc);
        self.in_cold(sc, |me| me.inline_out(ib, pc, dc, OUT_CONFLICT));
        let after = self.b.create_block();
        let refb = self.b.create_block();
        let youngb = self.b.create_block();
        let rm = self.cold();
        let tg = self.b.ins().band_imm(v, k.tag_mask);
        self.b.ins().brif(tg, after, &[], refb, &[]);
        self.b.switch_to_block(refb);
        let hv = self.header(v);
        let y = self.b.ins().band_imm(hv, k.young_bit);
        self.b.ins().brif(y, youngb, &[], after, &[]);
        self.b.switch_to_block(youngb);
        let ho = self.header(o);
        let xr = self.b.ins().bxor(ho, hv);
        let m = self.b.ins().band_imm(xr, k.nursery_mask);
        self.b.ins().brif(m, rm, &[], after, &[]);
        self.b.switch_to_block(rm);
        self.inline_out(ib, pc, dc, OUT_REMEMBER);
        self.b.switch_to_block(after);
    }

    // MARK: inlined sends, part 2, step 1: the special sends' inline forms

    /// `size` (`specialFastPath`, Special.swift: `case SpecialIndex.size`):
    /// a receiver that is an object (`rcv & objectTagMask == 0`) whose
    /// header's class index is exactly Array, or exactly ByteArray with a
    /// count field below the long-bytes sentinel; the answer is the count
    /// field, tagged. Checks in order: not tagged, the class, the sentinel.
    /// Anything else `k_special`. Counts `W_NFORM_SIZE`.
    fn form_size(&mut self, bd: &Body, i: &Ins, d: i64) {
        let k = self.k;
        let a = self.x(bd, d - 1);
        let slow = self.cold();
        let t = self.b.ins().band_imm(a, k.tag_mask);
        self.guard_not(t, slow);
        self.in_cold(slow, |me| me.special_slow(bd, i, d));
        let h = self.header(a);
        let cls = self.b.ins().band_imm(h, k.class_mask);
        let cm = self.b.ins().band_imm(h, k.count_mask);
        let cnt = self.b.ins().ushr_imm(cm, k.count_shift);
        let isarr = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_array);
        let isba = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_bytearray);
        let short = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, cnt, k.long_bytes_from);
        let baok = self.b.ins().band(isba, short);
        let ok = self.b.ins().bor(isarr, baok);
        self.guard(ok, slow);
        let c2 = self.b.ins().ishl_imm(cnt, 1);
        let r = self.b.ins().bor_imm(c2, 1);
        self.incr(k.w_nform_size);
        self.setx(bd, d - 1, r);
    }

    /// `//` and `\\` (`specialFastPath`'s arithmetic, `Machine.integerArith`
    /// `.intDiv` and `.mod`, Numbers.swift) on two SmallIntegers: both
    /// tagged SmallIntegers (one test), the divisor not 0, and for `//` not
    /// the one overflow (minVal // -1, a LargeInteger); then the quotient
    /// rounded toward minus infinity (`q -= 1` when the truncated remainder
    /// is not 0 and the signs differ) and the remainder `x - q * y`.
    /// Anything else `k_special`. Counts `W_NFORM_DIVMOD`.
    fn form_divmod(&mut self, bd: &Body, i: &Ins, d: i64) {
        let k = self.k;
        let a = self.x(bd, d - 2);
        let b = self.x(bd, d - 1);
        let both = self.b.ins().band(a, b);
        let t = self.b.ins().band_imm(both, 1);
        let slow = self.cold();
        self.guard(t, slow);
        self.in_cold(slow, |me| me.special_slow(bd, i, d));
        let x = self.b.ins().sshr_imm(a, 1);
        let y = self.b.ins().sshr_imm(b, 1);
        let z = self.b.ins().icmp_imm(IntCC::Equal, y, 0);
        self.guard_not(z, slow);
        if i.op == Op::IntDiv {
            let m1 = self.b.ins().icmp_imm(IntCC::Equal, y, -1);
            let mn = self.b.ins().icmp_imm(IntCC::Equal, x, -(1i64 << 62));
            let ov = self.b.ins().band(m1, mn);
            self.guard_not(ov, slow);
        }
        let q0 = self.b.ins().sdiv(x, y);
        let p0 = self.b.ins().imul(q0, y);
        let r0 = self.b.ins().isub(x, p0);
        let (q, r) = if k.flags & LOWER_BROKEN_FORM_TRUNC_DIV != 0 {
            (q0, r0)
        } else {
            let rx = self.b.ins().bxor(r0, y);
            let neg = self.b.ins().icmp_imm(IntCC::SignedLessThan, rx, 0);
            let rnz = self.b.ins().icmp_imm(IntCC::NotEqual, r0, 0);
            let adj = self.b.ins().band(neg, rnz);
            let q1 = self.b.ins().iadd_imm(q0, -1);
            let r1 = self.b.ins().iadd(r0, y);
            (self.b.ins().select(adj, q1, q0), self.b.ins().select(adj, r1, r0))
        };
        let v = if i.op == Op::IntDiv { q } else { r };
        let v2 = self.b.ins().ishl_imm(v, 1);
        let tv = self.b.ins().bor_imm(v2, 1);
        self.incr(k.w_nform_divmod);
        self.setx(bd, d - 2, tv);
    }

    /// `at:put:` (`specialFastPath`, `case SpecialIndex.atPut` for an
    /// Array): the receiver an object whose header's class index is exactly
    /// Array, not read-only, the index a SmallInteger from 1 to the count
    /// field; then the store as `F::store` makes one (the barrier word's
    /// test, the seq_cst store through the entry's state word, the
    /// post-store check, the young barrier) with every slow half `k_special`,
    /// where the VM runs the whole `at:put:` again through
    /// `storeWithBarrier` (a store done twice with one value). The answer is
    /// the value. No byte store. Counts `W_NFORM_ATPUT`.
    fn form_at_put(&mut self, bd: &Body, i: &Ins, d: i64) {
        let k = self.k;
        let rcv = self.x(bd, d - 3);
        let ix = self.x(bd, d - 2);
        let v = self.x(bd, d - 1);
        let slow = self.cold();
        let t1 = self.b.ins().band_imm(rcv, k.tag_mask);
        self.guard_not(t1, slow);
        self.in_cold(slow, |me| me.special_slow(bd, i, d));
        let t2 = self.b.ins().band_imm(ix, 1);
        self.guard(t2, slow);
        let h = self.header(rcv);
        let cls = self.b.ins().band_imm(h, k.class_mask);
        let isarr = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_array);
        self.guard(isarr, slow);
        if k.flags & LOWER_BROKEN_FORM_NO_READONLY == 0 {
            let ro = self.b.ins().band_imm(h, k.readonly_bit);
            self.guard_not(ro, slow);
        }
        let i1 = self.b.ins().sshr_imm(ix, 1);
        let kx = self.b.ins().iadd_imm(i1, -1);
        if k.flags & LOWER_BROKEN_FORM_NO_BOUNDS == 0 {
            let cm = self.b.ins().band_imm(h, k.count_mask);
            let cnt = self.b.ins().ushr_imm(cm, k.count_shift);
            let inb = self.b.ins().icmp(IntCC::UnsignedLessThan, kx, cnt);
            self.guard(inb, slow);
        }
        // The barrier word: while it is set the VM stores (before any store
        // here, so the marking barrier sees the old value).
        let fptr = self.ld(self.s, k.w_flag);
        let bw = self.ld32(fptr, 4 * k.flag_barrier_word);
        self.guard_not(bw, slow);
        let table = self.ld(self.s, k.w_table);
        let sw = self.b.ins().iadd(table, rcv);
        let e1 = self.ld(sw, 0);
        let heap = self.ld(self.s, k.w_heap);
        let body = self.b.ins().iadd(heap, e1);
        let off = self.b.ins().ishl_imm(kx, 3);
        let at = self.b.ins().iadd(body, off);
        let addr = self.b.ins().iadd_imm(at, 8);
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::new(STORE_HEAP));
        if k.flags & LOWER_BROKEN_FORM_PLAIN_STORE != 0 {
            self.b.ins().store(MemFlagsData::trusted(), v, addr, 0);
        } else {
            self.b.ins().atomic_store(MemFlagsData::trusted(), v, addr);
        }
        self.b.set_srcloc(cranelift_codegen::ir::SourceLoc::default());
        let e2 = self.b.ins().atomic_load(I, MemFlagsData::trusted(), sw);
        if k.flags & LOWER_BROKEN_FORM_NO_CHECK == 0 {
            // The post-store check: a relocating receiver, or one moved
            // since its state word was read (the VM stores again).
            let rel = self.b.ins().band_imm(e1, k.relocating_bit);
            self.guard_not(rel, slow);
            let ne = self.b.ins().icmp(IntCC::NotEqual, e2, e1);
            self.guard_not(ne, slow);
        } else {
            let _ = e2;
        }
        // The young barrier: a young value of another nursery than the
        // receiver's: the VM's store remembers it.
        let after = self.b.create_block();
        let refb = self.b.create_block();
        let youngb = self.b.create_block();
        let tv = self.b.ins().band_imm(v, k.tag_mask);
        self.b.ins().brif(tv, after, &[], refb, &[]);
        self.b.switch_to_block(refb);
        let hv = self.header(v);
        let y = self.b.ins().band_imm(hv, k.young_bit);
        self.b.ins().brif(y, youngb, &[], after, &[]);
        self.b.switch_to_block(youngb);
        let ho = self.header(rcv);
        let xr = self.b.ins().bxor(ho, hv);
        let m = self.b.ins().band_imm(xr, k.nursery_mask);
        self.b.ins().brif(m, slow, &[], after, &[]);
        self.b.switch_to_block(after);
        self.incr(k.w_nform_atput);
        self.setx(bd, d - 3, v);
    }

    /// Inlined sends, part 3, step 2: whether a primitive method of
    /// `primitive` with `argc` arguments has a form (`LOWER_PRIM_FORMS`).
    // MARK: part 4, allocation in compiled code

    /// The insertion barrier's own test for a value about to be stored
    /// into a fresh object of the nursery whose young mark is `ym`, made
    /// before the bump: an immediate, an old object or one young in this
    /// nursery goes on; one young in another nursery goes to `slow` (the
    /// VM's store remembers the holder for it, `rememberSlow`).
    fn young_ok(&mut self, v: Value, ym: Value, slow: Block) {
        let k = self.k;
        let ok = self.b.create_block();
        let refb = self.b.create_block();
        let yb = self.b.create_block();
        let t = self.b.ins().band_imm(v, k.tag_mask);
        self.b.ins().brif(t, ok, &[], refb, &[]);
        self.b.switch_to_block(refb);
        let h = self.header(v);
        let y = self.b.ins().band_imm(h, k.young_bit);
        self.b.ins().brif(y, yb, &[], ok, &[]);
        self.b.switch_to_block(yb);
        let x = self.b.ins().bxor(h, ym);
        let m = self.b.ins().band_imm(x, k.nursery_mask);
        self.b.ins().brif(m, slow, &[], ok, &[]);
        self.b.switch_to_block(ok);
    }
    /// The VM's young allocation restated (`placeYoungIfRoom`, `placeYoung`
    /// and `initializeObject`, Sources/KajoVM/Nursery/YoungAllocation.swift
    /// and ObjectMemory/Allocation.swift), test for test and store for
    /// store: `bytes > fastLimit`, `top + bytes > end` and `next ==
    /// stash.count` go to `slow`; then `top`, the stash's `next`, the body's
    /// back reference and words (`words`: each slot's value; else `fill` in
    /// every slot), the entry's header with the nursery's young mark, and
    /// last the entry's state word. Every word of the nursery is loaded
    /// here, at this allocation; every load is made before the first store,
    /// and nothing between the first store and the last calls, polls or can
    /// fault. `hdr0` is the header with no young mark, `bytes` the body's
    /// (the back reference included, a multiple of 8), both checked by the
    /// caller against the limits before they were computed. Answers the new
    /// oop.
    fn alloc_young(&mut self, y: Value, ym: Value, hdr0: Value, bytes: Value, words: &[Value], fill: Value, slow: Block) -> Value {
        let k = self.k;
        let fl = k.flags;
        if fl & LOWER_BROKEN_ALLOC_NO_FASTLIMIT == 0 {
            let lim = self.ld(y, k.na_fastlimit);
            let big = self.b.ins().icmp(IntCC::UnsignedGreaterThan, bytes, lim);
            self.guard_not(big, slow);
        }
        let top = self.ld(y, k.na_top);
        let nt = self.b.ins().iadd(top, bytes);
        if fl & LOWER_BROKEN_ALLOC_NO_END == 0 {
            let end = self.ld(y, k.na_end);
            let past = self.b.ins().icmp(IntCC::UnsignedGreaterThan, nt, end);
            self.guard_not(past, slow);
        }
        let next = self.ld(y, k.na_next);
        let cnt = self.ld(y, k.na_count);
        let none = self.b.ins().icmp(IntCC::Equal, next, cnt);
        self.guard_not(none, slow);
        let base = self.ld(y, k.na_base);
        let at = self.b.ins().ishl_imm(next, 2);
        let ap = self.b.ins().iadd(base, at);
        let idx = self.b.ins().uload32(MemFlagsData::trusted(), ap, 0);
        let e = self.b.ins().ishl_imm(idx, 4);
        let heap = self.ld(self.s, k.w_heap);
        let table = self.ld(self.s, k.w_table);
        let body = self.b.ins().iadd(heap, top);
        let ent = self.b.ins().iadd(table, e);
        let nw = self.b.ins().ushr_imm(bytes, 3);
        let nws = self.b.ins().ishl_imm(nw, k.backref_shift);
        let back = self.b.ins().bor(idx, nws);
        let header = if fl & LOWER_BROKEN_ALLOC_NO_YOUNG_MARK != 0 { hdr0 } else { self.b.ins().bor(hdr0, ym) };
        let next1 = self.b.ins().iadd_imm(next, 1);
        // The stores, in the VM's order.
        if fl & LOWER_BROKEN_ALLOC_STATE_FIRST != 0 { self.st_p(top, ent, 0, STORE_FRESH_STATE); }
        self.st_p(nt, y, k.na_top, STORE_NURSERY);
        if fl & LOWER_BROKEN_ALLOC_NO_NEXT == 0 { self.st_p(next1, y, k.na_next, STORE_NURSERY); }
        if fl & LOWER_BROKEN_ALLOC_NO_BACKREF == 0 { self.st_p(back, body, 0, STORE_FRESH_BODY); }
        if !words.is_empty() {
            for (i, w) in words.iter().enumerate() { self.st_p(*w, body, 8 + 8 * i as i64, STORE_FRESH_BODY); }
        } else {
            // Every slot word the fill: a loop from the first slot to the
            // body's end (no slot: none).
            let first = self.b.ins().iadd_imm(body, 8);
            let stop = self.b.ins().iadd(body, bytes);
            let lp = self.b.create_block();
            let done = self.b.create_block();
            self.b.append_block_param(lp, I);
            let empty = self.b.ins().icmp(IntCC::Equal, first, stop);
            self.b.ins().brif(empty, done, &[], lp, &[first.into()]);
            self.b.switch_to_block(lp);
            let q = self.b.block_params(lp)[0];
            self.st_p(fill, q, 0, STORE_FRESH_BODY);
            let q1 = self.b.ins().iadd_imm(q, 8);
            let more = self.b.ins().icmp(IntCC::UnsignedLessThan, q1, stop);
            self.b.ins().brif(more, lp, &[q1.into()], done, &[]);
            self.b.switch_to_block(done);
        }
        self.st_p(header, ent, 8, STORE_FRESH_HEADER);
        if fl & LOWER_BROKEN_ALLOC_STATE_FIRST == 0 { self.st_p(top, ent, 0, STORE_FRESH_STATE); }
        e
    }
    /// Part 4, step 3: `push_closure` of a block that needs no home
    /// (`pushClosure`, Sources/KajoVM/ObjectModel/Closures.swift): the block
    /// method read from the frame's method's literal frame, as the VM reads
    /// it (never folded: the method hash covers no block literal, so code
    /// bound to a method can meet another block method there), and its
    /// `needsHome` tested at run time; every value that goes into the
    /// closure (the receiver, the copied values; the block method is old and
    /// pinned for good, and the home nil) tested before the bump, then the
    /// closure with them in place of the fill. Any other case is VT_EXEC as
    /// today. Counts `W_NALLOC_CLOSURE`.
    fn form_closure(&mut self, bd: &Body, i: &Ins, d: i64) {
        let k = self.k;
        let copied = i.b;
        let slow = self.cold();
        let y = self.ld(self.s, k.w_young);
        self.guard(y, slow);
        self.in_cold(slow, |me| me.exec(bd, i, d));
        let ym = self.ld(y, k.na_youngmark);
        let mth = self.ld(self.hdr, k.f_method * 8);
        let lits = self.slot_c(mth, k.method_literals);
        let block = self.slot_c(lits, i.a);
        let bfl = self.slot_c(block, k.method_flags);
        let nh = self.b.ins().band_imm(bfl, k.mflag_needs_home << 1);
        self.guard_not(nh, slow);
        let rcv = self.ld(self.fp, 0);
        let mut vals = vec![];
        for j in 0..copied { vals.push(self.x(bd, d - copied + j)); }
        if k.flags & LOWER_BROKEN_ALLOC_NO_VALUE_TEST == 0 {
            self.young_ok(rcv, ym, slow);
            for v in vals.clone() { self.young_ok(v, ym, slow); }
        }
        let slots = k.closure_size + copied;
        let hdr0 = self.c(k.cls_blockclosure | slots << k.count_shift);
        let bytes = self.c(slots * 8 + 8);
        let nilv = self.c(k.nilv);
        let mut words = vec![nilv; slots as usize];
        words[k.closure_method as usize] = block;
        words[k.closure_receiver as usize] = rcv;
        words[k.closure_home as usize] = nilv;
        for (j, v) in vals.iter().enumerate() { words[(k.closure_size + j as i64) as usize] = *v; }
        let o = self.alloc_young(y, ym, hdr0, bytes, &words, nilv, slow);
        self.incr(k.w_nalloc_closure);
        self.setx(bd, d - copied, o);
    }
    /// Part 4, step 4: primitive 4 (`basicNew`, `size` 0) or 3 (`basicNew:`)
    /// in its method's activation, `primBasicNew`'s checks in its order
    /// (Sources/KajoVM/Interpreter/Primitives.swift): the receiver a
    /// behavior and the size a SmallInteger; its class index a SmallInteger
    /// above 0 and below the class count; not SmallInteger's, SmallFloat's
    /// or Character's, not sealed, and the class table's entry for it the
    /// receiver; the size not negative; then a fixed class with size 0, or
    /// a variable one with named + size slots within a block. Every other
    /// case (the byte and word kinds, a large object, a failure) runs
    /// `slow_body` (`k_prim`). The class table's and the formats' storage is
    /// loaded at this use (every writer runs in a stop or before the VM,
    /// the doc's step 4 table). Then `alloc_young` with nil in every slot,
    /// the answer in the receiver's slot, `W_NALLOC_BASICNEW` or `_BASICNEWN`
    /// bumped, and the caller's resume point. Ends the block.
    fn alloc_prim(&mut self, prim: i64, a: Value, c: Value, slow_body: impl FnOnce(&mut Self)) {
        let k = self.k;
        let r = self.ld(self.fp, 0);
        let slow = self.cold();
        let tr = self.b.ins().band_imm(r, k.tag_mask);
        self.guard_not(tr, slow);
        self.in_cold(slow, slow_body);
        let sh = self.ld(self.s, k.w_om_shared);
        let gc = self.ld(sh, k.shared_gc);
        let formats = self.ld(gc, k.gc_class_formats);
        let hr = self.header(r);
        let rc = self.b.ins().band_imm(hr, k.class_mask);
        let rco = self.b.ins().ishl_imm(rc, 3);
        let rfa = self.b.ins().iadd(formats, rco);
        let rf = self.ld(rfa, 0);
        let beh = self.b.ins().band_imm(rf, k.fmt_behaviors);
        self.guard(beh, slow);
        let n = if prim == 3 {
            let x = self.ld(self.fp, 8);
            let tx = self.b.ins().band_imm(x, 1);
            self.guard(tx, slow);
            Some(x)
        } else { None };
        let ix = self.slot_c(r, k.class_index_slot);
        let ti = self.b.ins().band_imm(ix, 1);
        self.guard(ti, slow);
        let ci = self.b.ins().sshr_imm(ix, 1);
        let pos = self.b.ins().icmp_imm(IntCC::SignedGreaterThan, ci, 0);
        self.guard(pos, slow);
        let count = self.ld(gc, k.gc_class_count);
        let inb = self.b.ins().icmp(IntCC::SignedLessThan, ci, count);
        self.guard(inb, slow);
        for imm in [k.cls_smallint, k.cls_smallfloat, k.cls_character] {
            let is = self.b.ins().icmp_imm(IntCC::Equal, ci, imm);
            self.guard_not(is, slow);
        }
        let cio = self.b.ins().ishl_imm(ci, 3);
        let fa = self.b.ins().iadd(formats, cio);
        let f = self.ld(fa, 0);
        let sealed = self.b.ins().band_imm(f, k.fmt_sealed);
        self.guard_not(sealed, slow);
        let tab = self.ld(gc, k.gc_class_table);
        let ta = self.b.ins().iadd(tab, cio);
        let co = self.ld(ta, 0);
        let same = self.b.ins().icmp(IntCC::Equal, co, r);
        self.guard(same, slow);
        let named = self.b.ins().band_imm(f, k.fmt_named_mask);
        let kind = self.b.ins().ushr_imm(f, k.fmt_kind_shift);
        let kind = self.b.ins().band_imm(kind, 7);
        let slots = match n {
            None => {
                // basicNew: size 0; a fixed or a variable class.
                let pointers = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, kind, 1);
                self.guard(pointers, slow);
                named
            }
            Some(x) => {
                let nn = self.b.ins().sshr_imm(x, 1);
                let neg = self.b.ins().icmp_imm(IntCC::SignedLessThan, nn, 0);
                self.guard_not(neg, slow);
                // A fixed class: n must be 0; a variable one: named + n.
                let fixed = self.b.ins().icmp_imm(IntCC::Equal, kind, 0);
                let var = self.b.ins().icmp_imm(IntCC::Equal, kind, 1);
                let z = self.b.ins().icmp_imm(IntCC::Equal, nn, 0);
                let fixed_ok = if k.flags & LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE != 0 { fixed } else { self.b.ins().band(fixed, z) };
                let ok = self.b.ins().bor(fixed_ok, var);
                self.guard(ok, slow);
                // The count first, before any arithmetic on it: within a
                // block (the VM's large object past it is `k_prim`'s).
                let small = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, nn, k.max_slots);
                self.guard(small, slow);
                self.b.ins().iadd(named, nn)
            }
        };
        let fits = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, slots, k.max_slots);
        self.guard(fits, slow);
        let y = self.ld(self.s, k.w_young);
        self.guard(y, slow);
        let ym = self.ld(y, k.na_youngmark);
        let sh8 = self.b.ins().ishl_imm(slots, k.count_shift);
        let hdr0 = self.b.ins().bor(ci, sh8);
        let b8 = self.b.ins().ishl_imm(slots, 3);
        let bytes = self.b.ins().iadd_imm(b8, 8);
        let nilv = self.c(k.nilv);
        let o = self.alloc_young(y, ym, hdr0, bytes, &[], nilv, slow);
        self.st(o, self.fp, 0);
        self.incr(if prim == 3 { k.w_nalloc_basicnewn } else { k.w_nalloc_basicnew });
        let r0 = self.b.ins().ushr_imm(c, 32);
        let ri = self.b.ins().band_imm(r0, (1 << 22) - 1);
        let (fnv, rpc) = self.resume_entry(ri);
        let z = self.c(0);
        self.tail_ind(fnv, a, self.hdr, o, rpc, z);
    }
    fn has_prim_form(primitive: i64, argc: i64) -> bool {
        matches!((primitive, argc), (132, 1) | (117, 1) | (133, 0) | (54, 1) | (19, 0) | (124, 1) | (136, 1))
    }
    /// `1 <= i <= cnt` on the tagged argument `t` (a SmallInteger already),
    /// before any arithmetic on it: `t >= 3` and `t <= 2 * cnt + 1`.
    fn prim_index(&mut self, t: Value, cnt: Value, slow: Block) {
        let lo = self.b.ins().icmp_imm(IntCC::SignedGreaterThanOrEqual, t, 3);
        self.guard(lo, slow);
        if self.k.flags & LOWER_BROKEN_PRIM_NO_BOUNDS == 0 {
            let c2 = self.b.ins().ishl_imm(cnt, 1);
            let hi = self.b.ins().bor_imm(c2, 1);
            let ok = self.b.ins().icmp(IntCC::SignedLessThanOrEqual, t, hi);
            self.guard(ok, slow);
        }
    }
    /// Inlined sends, part 3, step 2: the primitive method's own form in
    /// its activation (the doc's tables, "Step 2: the forms' tables").
    /// fp the receiver's slot, a the caller's fp, c resume << 32 | pc << 8
    /// | length. A failed check runs `slow_body` (`k_prim`, which must end
    /// the block); an answer is stored in the receiver's slot, its word
    /// bumped, and the caller's resume point tail-called with it. Ends the
    /// block.
    fn prim_form(&mut self, prim: i64, a: Value, c: Value, slow_body: impl FnOnce(&mut Self)) {
        let k = self.k;
        let r = self.ld(self.fp, 0);
        let (v, word) = if prim == 19 {
            // identityHash: a SmallInteger itself, anything else its entry
            // index (raw >> 4), tagged. No way to the VM.
            let t = self.b.ins().band_imm(r, 1);
            let e = self.b.ins().ushr_imm(r, 4);
            let e2 = self.b.ins().ishl_imm(e, 1);
            let ev = self.b.ins().bor_imm(e2, 1);
            (self.b.ins().select(t, r, ev), k.w_nprim[4])
        } else if prim == 54 {
            let x = self.ld(self.fp, 8);
            let both = self.b.ins().band(r, x);
            let t = self.b.ins().band_imm(both, 1);
            let slow = self.cold();
            self.guard(t, slow);
            self.in_cold(slow, slow_body);
            (both, k.w_nprim[3])
        } else {
            let slow = self.cold();
            let tr = self.b.ins().band_imm(r, k.tag_mask);
            self.guard_not(tr, slow);
            self.in_cold(slow, slow_body);
            let h = self.header(r);
            let cm = self.b.ins().band_imm(h, k.count_mask);
            let cnt = self.b.ins().ushr_imm(cm, k.count_shift);
            let bytes = self.b.ins().band_imm(h, k.bytes_bit);
            if prim == 117 { self.guard_not(bytes, slow); } else { self.guard(bytes, slow); }
            if prim == 133 {
                // byteSize answers the count: a long object's is in its back
                // reference (the field holds the sentinel).
                if k.flags & LOWER_BROKEN_PRIM_NO_LONG == 0 {
                    let short = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, cnt, k.long_bytes_from);
                    self.guard(short, slow);
                }
                let c2 = self.b.ins().ishl_imm(cnt, 1);
                (self.b.ins().bor_imm(c2, 1), k.w_nprim[2])
            } else {
                if prim == 124 || prim == 136 {
                    let cls = self.b.ins().band_imm(h, k.class_mask);
                    let s1 = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_string);
                    let s2 = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_symbol);
                    let txt = self.b.ins().bor(s1, s2);
                    self.guard(txt, slow);
                }
                let x = self.ld(self.fp, 8);
                let tx = self.b.ins().band_imm(x, 1);
                self.guard(tx, slow);
                // A long byte object's count field (the sentinel) is never
                // more than its length, so an index within the field is in
                // bounds either way (AGENTS.md, "A sentinel in the count
                // field"): no long-object test for a read.
                self.prim_index(x, cnt, slow);
                if prim == 117 && k.flags & LOWER_BROKEN_PRIM_NO_BARRIER == 0 {
                    // keepAliveRead's barrier word: not 0, the VM reads.
                    let fptr = self.ld(self.s, k.w_flag);
                    let bw = self.ld32(fptr, 4 * k.flag_barrier_word);
                    self.guard_not(bw, slow);
                }
                let i1 = self.b.ins().sshr_imm(x, 1);
                let kx = self.b.ins().iadd_imm(i1, -1);
                if prim == 117 {
                    (self.slot_v(r, kx), k.w_nprim[1])
                } else {
                    let body = self.body_of(r);
                    let at = self.b.ins().iadd(body, kx);
                    let byte = self.b.ins().uload8(I, MemFlagsData::trusted(), at, 8);
                    if prim == 132 {
                        let b2 = self.b.ins().ishl_imm(byte, 1);
                        (self.b.ins().bor_imm(b2, 1), k.w_nprim[0])
                    } else {
                        let ascii = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, byte, 0x80);
                        self.guard(ascii, slow);
                        if prim == 124 {
                            let b4 = self.b.ins().ishl_imm(byte, 4);
                            (self.b.ins().bor_imm(b4, k.char_tag), k.w_nprim[5])
                        } else {
                            (self.c(1 << 1 | 1), k.w_nprim[6])
                        }
                    }
                }
            }
        };
        self.st(v, self.fp, 0);
        self.incr(word);
        let r0 = self.b.ins().ushr_imm(c, 32);
        let ri = self.b.ins().band_imm(r0, (1 << 22) - 1);
        let (fnv, rpc) = self.resume_entry(ri);
        let z = self.c(0);
        self.tail_ind(fnv, a, self.hdr, v, rpc, z);
    }

    fn instruction(&mut self, bd: &Body, i: &Ins) {
        let k = self.k;
        let p = bd.p;
        let d = i.depth;
        let next = i.offset + i.length;
        let mut ended = false;
        let fpath = if k.flags & LOWER_FLOAT_PATH != 0 { p.float_pc(i.offset) } else { None };
        match i.op {
            // Step 2: the float path, in place of the SmallInteger path.
            _ if fpath.is_some() => {
                let a = self.x(bd, d - 2);
                let b = self.x(bd, d - 1);
                let slow = self.cold();
                self.in_cold(slow, |me| me.special_slow(bd, i, d));
                let x = self.to_f64(a, slow);
                let y = if fpath == Some(true) { self.float_decode(b) } else { self.to_f64(b, slow) };
                match i.op {
                    Op::Add | Op::Sub | Op::Mul | Op::Div => {
                        let r = match i.op {
                            Op::Add => self.b.ins().fadd(x, y),
                            Op::Sub => self.b.ins().fsub(x, y),
                            Op::Mul => self.b.ins().fmul(x, y),
                            _ => {
                                let zero = self.b.ins().f64const(0.0);
                                let yz = self.b.ins().fcmp(FloatCC::Equal, y, zero);
                                self.guard_not(yz, slow);
                                self.b.ins().fdiv(x, y)
                            }
                        };
                        let (fits, enc) = self.float_encode(r);
                        self.guard(fits, slow);
                        self.incr(k.w_nfloats);
                        self.setx(bd, d - 2, enc);
                    }
                    _ => {
                        let fcc = match i.op {
                            Op::Lt => FloatCC::LessThan, Op::Gt => FloatCC::GreaterThan,
                            Op::Le => FloatCC::LessThanOrEqual, Op::Ge => FloatCC::GreaterThanOrEqual,
                            Op::Eq => FloatCC::Equal, _ => FloatCC::NotEqual,
                        };
                        let fc = self.b.ins().fcmp(fcc, x, y);
                        self.incr(k.w_nfloats);
                        if self.fusible(bd, next, d) {
                            self.branch_for(bd, next, d, fc);
                            ended = true;
                        } else {
                            let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                            let r = self.b.ins().select(fc, tv, fv);
                            self.setx(bd, d - 2, r);
                        }
                    }
                }
            }
            Op::PushTemp => { let v = self.ld(self.fp, (1 + i.a) * 8); self.setx(bd, d, v); }
            Op::PushLit => { let v = self.c(p.m.lits[i.a as usize] as i64); self.setx(bd, d, v); }
            Op::PushSelf => { let v = self.ld(self.fp, 0); self.setx(bd, d, v); }
            Op::PushIvar if !i.extended => {
                let r = self.ld(self.fp, 0);
                let slow = self.cold();
                self.slot_guard(r, i.a, false, slow, |me| me.fail(bd, next, d, i.length, r));
                let v = self.slot_c(r, i.a);
                self.setx(bd, d, v);
            }
            Op::StoreTemp => { let v = self.x(bd, d - 1); self.st(v, self.fp, (1 + i.a) * 8); }
            Op::Pop => {}
            Op::Dup => { let v = self.x(bd, d - 1); self.setx(bd, d, v); }
            Op::PushNil => { let v = self.c(k.nilv); self.setx(bd, d, v); }
            Op::PushTrue => { let v = self.c(k.truev); self.setx(bd, d, v); }
            Op::PushFalse => { let v = self.c(k.falsev); self.setx(bd, d, v); }
            Op::PushInt => { let v = self.c(i.a << 1 | 1); self.setx(bd, d, v); }
            Op::Send if !i.extended => { self.send(bd, i, d); ended = true; }
            Op::ReturnTop | Op::BlockReturn => { let v = self.x(bd, d - 1); self.ret(bd, v, d, next); ended = true; }
            Op::ReturnSelf => { let v = self.ld(self.fp, 0); self.ret(bd, v, d, next); ended = true; }
            Op::Jump => {
                let t = next + i.a;
                if i.a < 0 { self.poll(bd, t, d); }
                self.go_to(bd, t, d, i.a < 0);
                ended = true;
            }
            Op::JumpIfTrue | Op::JumpIfFalse => {
                let t = next + i.a;
                let (taken, other) = if i.op == Op::JumpIfTrue { (k.truev, k.falsev) } else { (k.falsev, k.truev) };
                let cv = self.x(bd, d - 1);
                let is_taken = self.b.ins().icmp_imm(IntCC::Equal, cv, taken);
                let takenb = self.b.create_block();
                let notb = self.b.create_block();
                self.b.ins().brif(is_taken, takenb, &[], notb, &[]);
                self.b.switch_to_block(takenb);
                if i.a < 0 { self.poll(bd, t, d - 1); }
                self.go_to(bd, t, d - 1, i.a < 0);
                self.b.switch_to_block(notb);
                let is_other = self.b.ins().icmp_imm(IntCC::Equal, cv, other);
                let slow = self.cold();
                self.guard(is_other, slow);
                self.in_cold(slow, |me| me.fail(bd, next, d, 1 << 8 | i.length, cv));
            }
            Op::Add | Op::Sub | Op::Mul => {
                let a = self.x(bd, d - 2);
                let b = self.x(bd, d - 1);
                let both = self.b.ins().band(a, b);
                let t = self.b.ins().band_imm(both, 1);
                let slow = self.cold();
                self.guard(t, slow);
                self.in_cold(slow, |me| me.special_slow(bd, i, d));
                let b1 = self.b.ins().iadd_imm(b, -1);
                let (r, of) = match i.op {
                    Op::Add => self.b.ins().sadd_overflow(a, b1),
                    Op::Sub => self.b.ins().ssub_overflow(a, b1),
                    _ => {
                        let a1 = self.b.ins().sshr_imm(a, 1);
                        self.b.ins().smul_overflow(a1, b1)
                    }
                };
                self.guard_not(of, slow);
                let r = if i.op == Op::Mul { self.b.ins().bor_imm(r, 1) } else { r };
                self.setx(bd, d - 2, r);
            }
            Op::Lt | Op::Gt | Op::Le | Op::Ge | Op::Eq | Op::Ne => {
                let a = self.x(bd, d - 2);
                let b = self.x(bd, d - 1);
                let both = self.b.ins().band(a, b);
                let t = self.b.ins().band_imm(both, 1);
                let slow = self.cold();
                self.guard(t, slow);
                self.in_cold(slow, |me| me.special_slow(bd, i, d));
                let cc = match i.op {
                    Op::Lt => IntCC::SignedLessThan, Op::Gt => IntCC::SignedGreaterThan,
                    Op::Le => IntCC::SignedLessThanOrEqual, Op::Ge => IntCC::SignedGreaterThanOrEqual,
                    Op::Eq => IntCC::Equal, _ => IntCC::NotEqual,
                };
                let c = self.b.ins().icmp(cc, a, b);
                if self.fusible(bd, next, d) {
                    self.branch_for(bd, next, d, c);
                    ended = true;
                } else {
                    let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                    let r = self.b.ins().select(c, tv, fv);
                    self.setx(bd, d - 2, r);
                }
            }
            Op::Identical | Op::NotIdentical => {
                let a = self.x(bd, d - 2);
                let b = self.x(bd, d - 1);
                let c = self.b.ins().icmp(if i.op == Op::Identical { IntCC::Equal } else { IntCC::NotEqual }, a, b);
                let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                let r = self.b.ins().select(c, tv, fv);
                self.setx(bd, d - 2, r);
            }
            Op::IsNil | Op::NotNil => {
                let a = self.x(bd, d - 1);
                let c = self.b.ins().icmp_imm(if i.op == Op::IsNil { IntCC::Equal } else { IntCC::NotEqual }, a, k.nilv);
                let (tv, fv) = (self.c(k.truev), self.c(k.falsev));
                let r = self.b.ins().select(c, tv, fv);
                self.setx(bd, d - 1, r);
            }
            Op::At => {
                let a = self.x(bd, d - 2);
                let ix = self.x(bd, d - 1);
                let slow = self.cold();
                let t1 = self.b.ins().band_imm(a, k.tag_mask);
                self.guard_not(t1, slow);
                self.in_cold(slow, |me| me.special_slow(bd, i, d));
                let t2 = self.b.ins().band_imm(ix, 1);
                self.guard(t2, slow);
                let h = self.header(a);
                let cls = self.b.ins().band_imm(h, k.class_mask);
                let isarr = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_array);
                self.guard(isarr, slow);
                let i1 = self.b.ins().sshr_imm(ix, 1);
                let kx = self.b.ins().iadd_imm(i1, -1);
                let cm = self.b.ins().band_imm(h, k.count_mask);
                let cnt = self.b.ins().ushr_imm(cm, k.count_shift);
                let inb = self.b.ins().icmp(IntCC::UnsignedLessThan, kx, cnt);
                self.guard(inb, slow);
                let v = self.slot_v(a, kx);
                self.setx(bd, d - 2, v);
            }
            Op::Value | Op::Value1 | Op::Value2 => {
                let n = i.special_argc;
                let ri = p.resume_index(next).unwrap_or(0) as i64;
                let cv = self.x(bd, d - 1 - n);
                let slow = self.cold();
                let t = self.b.ins().band_imm(cv, k.tag_mask);
                self.guard_not(t, slow);
                self.in_cold(slow, |me| me.special_slow(bd, i, d));
                let h = self.header(cv);
                let cls = self.b.ins().band_imm(h, k.class_mask);
                let isbc = self.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_blockclosure);
                self.guard(isbc, slow);
                let mth = self.slot_c(cv, k.closure_method);
                let ntab = self.ld(self.s, k.w_ntab);
                let line = self.b.ins().iadd(ntab, mth);
                let bfn = self.ld(line, 0);
                self.guard(bfn, slow);
                self.flush(bd, d);
                let nfp = self.b.ins().iadd_imm(self.hdr, (k.hw + d - 1 - n) * 8);
                let cw = self.c(ri << 32 | next << 8 | n);
                self.tail_ind(bfn, nfp, self.hdr, self.fp, cv, cw);
                ended = true;
            }
            // Inlined sends, part 2, step 1: the forms (`LOWER_SPECIAL_FORMS`).
            Op::Size if k.flags & LOWER_SPECIAL_FORMS != 0 => self.form_size(bd, i, d),
            Op::IntDiv | Op::Mod if k.flags & LOWER_SPECIAL_FORMS != 0 => self.form_divmod(bd, i, d),
            Op::AtPut if k.flags & LOWER_SPECIAL_FORMS != 0 => self.form_at_put(bd, i, d),
            Op::Div | Op::IntDiv | Op::Mod | Op::AtPut | Op::Size => { self.special_slow(bd, i, d); ended = true; }
            // Inlined sends, part 3, step 3: `class_of` (`v1Instruction`,
            // `om.classOop(classIndexOf(om, top))`): the class index as a
            // send's probe takes it, then the class table's entry, its
            // storage's address loaded again here (every writer runs in a
            // stop; docs/modules/inlined-sends.md, "Step 3"). Counts
            // `W_NEXEC_CLASSOF`.
            Op::ClassOf if k.flags & LOWER_EXEC_FORMS != 0 && !i.extended => {
                let v = self.x(bd, d - 1);
                let ci = self.classof(v);
                let sh = self.ld(self.s, k.w_om_shared);
                let gc = self.ld(sh, k.shared_gc);
                let tab = self.ld(gc, k.gc_class_table);
                let off = self.b.ins().ishl_imm(ci, 3);
                let at = self.b.ins().iadd(tab, off);
                let co = self.ld(at, 0);
                self.incr(k.w_nexec_classof);
                self.setx(bd, d - 1, co);
            }
            // Inlined sends, part 4, step 3: a closure whose block needs no
            // home, made here.
            Op::PushClosure if k.flags & LOWER_ALLOC_FORMS != 0 && !i.extended && !p.m.home_lits.contains(&i.a)
                && p.m.lits.get(i.a as usize).is_some() && i.b >= 0 && i.b <= 255 => self.form_closure(bd, i, d),
            Op::StoreIvar if !i.extended => {
                let o = self.ld(self.fp, 0);
                let v = self.x(bd, d - 1);
                let slow = self.cold();
                self.slot_guard(o, i.a, true, slow, |me| me.exec(bd, i, d));
                self.store(bd, o, i.a, v, k.site_ivar, next);
            }
            Op::StoreTvSlot if !i.extended => {
                let o = self.ld(self.fp, (1 + i.b) * 8);
                let v = self.x(bd, d - 1);
                let slow = self.cold();
                self.slot_guard(o, i.a, true, slow, |me| me.exec(bd, i, d));
                self.store(bd, o, i.a, v, k.site_tv, next);
            }
            Op::PushTvSlot if !i.extended => {
                let o = self.ld(self.fp, (1 + i.b) * 8);
                let slow = self.cold();
                self.slot_guard(o, i.a, false, slow, |me| me.fail(bd, next, d, i.length, o));
                let v = self.slot_c(o, i.a);
                self.setx(bd, d, v);
            }
            _ => { self.exec(bd, i, d); ended = true; }
        }
        if !ended {
            match bd.blk.get(&next) {
                Some(nb) => { self.b.ins().jump(*nb, &[]); }
                // Review F7: a planning bug is found when the module is
                // made (a panic, caught and answered 2), not as a trap
                // when a program reaches the path.
                None => panic!("method {}: the instruction at pc {} falls through to pc {next}, which has no block",
                               p.m.name, i.offset),
            }
        }
    }
}

// MARK: building the module

struct Gen {
    k: K,
    plans: Vec<Plan>,
    ksig: Signature,
    cc: CallConv,
    frontend: cranelift_codegen::isa::TargetFrontendConfig,
}

fn start<'a>(
    ctx: &'a mut Context, fctx: &'a mut FunctionBuilderContext, module: &'a mut dyn Module, g: &'a Gen, ids: &'a Ids,
) -> (F<'a>, [Value; 3]) {
    ctx.func.signature = g.ksig.clone();
    let mut b = FunctionBuilder::new(&mut ctx.func, fctx);
    let entry = b.create_block();
    b.append_block_params_for_function_params(entry);
    b.switch_to_block(entry);
    let p: Vec<Value> = b.block_params(entry).to_vec();
    (
        F { b, module, k: &g.k, ids, ksig: &g.ksig, cc: g.cc, s: p[0], fp: p[1], hdr: p[2],
            refs: HashMap::new(), csigs: HashMap::new(), ksigref: None },
        [p[3], p[4], p[5]],
    )
}

fn finish(f: F, g: &Gen) {
    let mut b = f.b;
    b.seal_all_blocks();
    b.finalize(g.frontend);
}

/// The fields of a packed word in a shared function.
fn unpack(f: &mut F, w: Value) -> (Value, Value, Value, Value) {
    let pc = f.b.ins().band_imm(w, (1 << 24) - 1);
    let d0 = f.b.ins().ushr_imm(w, 24);
    let d = f.b.ins().band_imm(d0, (1 << 13) - 1);
    let n0 = f.b.ins().ushr_imm(w, 37);
    let dn = f.b.ins().band_imm(n0, (1 << 13) - 1);
    let x = f.b.ins().ushr_imm(w, 50);
    (pc, d, dn, x)
}

/// hdr + (headerWords - 1 + d) words: the top operand's address at depth d.
fn sp_at(f: &mut F, d: Value) -> Value {
    let off = f.b.ins().ishl_imm(d, 3);
    let p = f.b.ins().iadd(f.hdr, off);
    f.b.ins().iadd_imm(p, (f.k.hw - 1) * 8)
}

/// Tail-call `cont` at `pc` with the top operand at depth `dn` in `a`.
fn continue_at(f: &mut F, cont: Value, pc: Value, dn: Value) {
    let sp = sp_at(f, dn);
    let top = f.ld(sp, 0);
    let z = f.c(0);
    f.tail_ind(cont, f.fp, f.hdr, top, pc, z);
}

/// The bit of a VT_POLL_JUMP pc that asks the VM to leave at once (the
/// registers saved, no poll), as a failed `nativeResume` does.
const LEAVE_BIT: i64 = 1 << 62;

/// Continue in the cold function of the frame's own method at `pc`, `dn`
/// operands deep. Inlined sends, part 1a, step 0: a line emptied meanwhile
/// (no group) leaves for the driver through VT_POLL_JUMP with `LEAVE_BIT`.
fn continue_cold(f: &mut F, pc: Value, dn: Value) {
    let m = f.ld(f.hdr, f.k.f_method * 8);
    let ntab = f.ld(f.s, f.k.w_ntab);
    let line = f.b.ins().iadd(ntab, m);
    let grp = f.ld(line, 8);
    let none = f.cold();
    f.guard(grp, none);
    f.in_cold(none, |me| {
        let sp = sp_at(me, dn);
        let lp = me.b.ins().bor_imm(pc, LEAVE_BIT);
        let r = me.vt(VT_POLL_JUMP, &[me.s, lp, sp, me.fp, me.hdr], true);
        me.out_or_return(r);
    });
    let cold = f.ld(grp, 24);
    let z = f.c(0);
    f.tail_ind(cold, f.fp, f.hdr, z, pc, z);
}

/// The size part's send helper's body (`k_send`), shared with part 2b's
/// `k_special_send`: a the selector, b next << 8 | length, c resume << 32 |
/// d << 8 | argc, the operands flushed. The poll's slow half, a miss and a
/// method with no native code tail-call their functions, so it holds no
/// ordinary call. Ends the block.
fn send_helper(f: &mut F, ids: &Ids, a: Value, b: Value, c: Value) {
    let k = f.k;
    let due = f.due();
    let pollb = f.b.create_block();
    let go = f.b.create_block();
    f.b.set_cold_block(pollb);
    f.b.ins().brif(due, pollb, &[], go, &[]);
    f.b.switch_to_block(pollb);
    f.tail(ids.sh.poll_send, f.fp, f.hdr, a, b, c);
    f.b.switch_to_block(go);
    if k.flags & (LOWER_BROKEN_NO_SEND_COUNT | LOWER_BROKEN_HELPER_NO_COUNT) == 0 { f.incr(k.w_sends); }
    let argc = f.b.ins().band_imm(c, 255);
    let d0 = f.b.ins().ushr_imm(c, 8);
    let d = f.b.ins().band_imm(d0, (1 << 24) - 1);
    let sp = sp_at(f, d);
    let ao = f.b.ins().ishl_imm(argc, 3);
    let rp = f.b.ins().isub(sp, ao);
    let rcv = f.ld(rp, 0);
    let cls = f.classof(rcv);
    let cache = f.ld(f.s, k.w_cache);
    let s4 = f.b.ins().ushr_imm(a, 4);
    let mixed = f.b.ins().bxor(s4, cls);
    let idx = f.b.ins().band_imm(mixed, k.cache_entries - 1);
    let off = f.b.ins().imul_imm(idx, k.cache_stride);
    let e = f.b.ins().iadd(cache, off);
    let ecls = f.ld(e, k.cache_cls);
    let esel = f.ld(e, k.cache_sel);
    let c1 = f.b.ins().icmp(IntCC::Equal, ecls, cls);
    let c2 = f.b.ins().icmp(IntCC::Equal, esel, a);
    let hit = f.b.ins().band(c1, c2);
    let rest = f.b.create_block();
    f.b.set_cold_block(rest);
    let hb = f.b.create_block();
    f.b.ins().brif(hit, hb, &[], rest, &[]);
    f.b.switch_to_block(rest);
    f.tail(ids.sh.send_rest, f.fp, f.hdr, a, b, c);
    f.b.switch_to_block(hb);
    let m = f.ld(e, k.cache_method);
    let ntab = f.ld(f.s, k.w_ntab);
    let line = f.b.ins().iadd(ntab, m);
    let act = f.ld(line, 0);
    let nb = f.b.create_block();
    f.b.ins().brif(act, nb, &[], rest, &[]);
    f.b.switch_to_block(nb);
    f.incr(k.w_nsends);
    let ri = f.b.ins().ushr_imm(c, 32);
    let rhi = f.b.ins().ishl_imm(ri, 32);
    let c6 = f.b.ins().bor(rhi, b);
    f.tail_ind(act, rp, f.hdr, f.fp, m, c6);
}

fn define_shared(module: &mut dyn Module, g: &Gen, ids: &Ids, ctx: &mut Context, fctx: &mut FunctionBuilderContext) -> Result<(), Fail> {
    let k = &g.k;
    macro_rules! def {
        ($id:expr, |$f:ident, $a:ident, $b:ident, $c:ident| $body:block) => {{
            let (mut $f, [$a, $b, $c]) = start(ctx, fctx, module, g, ids);
            let _ = ($a, $b, $c);
            $body
            finish($f, g);
            #[cfg(test)]
            SHARED_IR.with(|s| s.borrow_mut().push((module.declarations().get_function_decl($id).name.clone().unwrap_or_default(),
                                                     ctx.func.display().to_string())));
            // A shared function is every group's: its failure is the batch's.
            module.define_function($id, ctx).map_err(|e| Fail::Batch(format!("a shared function: {e}")))?;
            record_stores(module, $id, ctx, g.k.flags);
            module.clear_context(ctx);
        }};
    }
    // a the packed word (next, d, dn, index << 8 | argc), b the continuation.
    def!(ids.sh.special, |f, a, b, c| {
        let (pc, d, dn, x) = unpack(&mut f, a);
        let sp = sp_at(&mut f, d);
        let r = f.vt(VT_SPECIAL, &[f.s, pc, sp, f.fp, f.hdr, x], true);
        f.kgo(r);
        continue_at(&mut f, b, pc, dn);
    });
    // a the packed word (the instruction's pc, d, dn, its length), b the continuation.
    def!(ids.sh.exec, |f, a, b, c| {
        let (pc, d, dn, len) = unpack(&mut f, a);
        let sp = sp_at(&mut f, d);
        let r = f.vt(VT_EXEC, &[f.s, pc, sp, f.fp, f.hdr], true);
        f.kgo(r);
        let next = f.b.ins().iadd(pc, len);
        continue_at(&mut f, b, next, dn);
    });
    // a the packed word (next, d, -, kind << 8 | length), b the value.
    def!(ids.sh.fail, |f, a, b, c| {
        let (pc, d, _dn, x) = unpack(&mut f, a);
        let sp = sp_at(&mut f, d);
        let r = f.vt(VT_FAIL, &[f.s, pc, sp, f.fp, f.hdr, x, b], true);
        f.out_or_return(r);
    });
    // a the packed word (the target, d, d, -), b the continuation.
    def!(ids.sh.poll_jump, |f, a, b, c| {
        let (pc, d, dn, _x) = unpack(&mut f, a);
        let sp = sp_at(&mut f, d);
        let r = f.vt(VT_POLL_JUMP, &[f.s, pc, sp, f.fp, f.hdr], true);
        f.kgo(r);
        continue_at(&mut f, b, pc, dn);
    });
    // a the selector, b next << 8 | length, c resume << 32 | d << 8 | argc.
    def!(ids.sh.poll_send, |f, a, b, c| {
        let next = f.b.ins().ushr_imm(b, 8);
        let len = f.b.ins().band_imm(b, 255);
        let d0 = f.b.ins().ushr_imm(c, 8);
        let d = f.b.ins().band_imm(d0, (1 << 24) - 1);
        let sp = sp_at(&mut f, d);
        let r = f.vt(VT_POLL_SEND, &[f.s, next, sp, f.fp, f.hdr, len], true);
        f.kgo(r);
        if k.flags & LOWER_BROKEN_NO_SEND_COUNT == 0 { f.incr(k.w_sends); }
        f.tail(ids.sh.send_rest, f.fp, f.hdr, a, b, c);
    });
    // The size part: the cold functions' send helper. a the selector, b
    // next << 8 | length, c resume << 32 | d << 8 | argc (send_rest's
    // words). The poll's slow half, a miss and a method with no native
    // code tail-call their functions, so it holds no ordinary call.
    if let Some(helper) = ids.sh.send {
        def!(helper, |f, a, b, c| {
            send_helper(&mut f, ids, a, b, c);
        });
    }
    // Inlined sends, part 2b: a special site's slow block under
    // `LOWER_SPECIAL_SENDS`, one tail call of this function with the
    // operands flushed. a the packed word `k_special` takes (next, d, dn,
    // index << 8 | argc), b the continuation, c the special selector's oop
    // | resume << 32 | kind << 56 (`special_kind`). The receivers the VM's
    // fast path takes for the selector (`specialFastPath`: a number for the
    // arithmetic and the comparisons, exactly an Array or a ByteArray for
    // `at:`, `at:put:` and `size`, a BlockClosure for the `value`s) go to
    // `k_special` with a and b as they came; every other receiver is sent
    // the selector, as the plain send in a cold function sends it (the
    // poll, the count, the probe, the native activation, `k_poll_send` or
    // `k_send_rest`), counted in `W_NSPECIAL_SENDS`. Holds no ordinary call.
    if let Some(id) = ids.sh.special_send {
        def!(id, |f, a, b, c| {
            let (next, d, _dn, x) = unpack(&mut f, a);
            let argc = f.b.ins().band_imm(x, 255);
            let sp = sp_at(&mut f, d);
            let ao = f.b.ins().ishl_imm(argc, 3);
            let rp = f.b.ins().isub(sp, ao);
            let rcv = f.ld(rp, 0);
            let kind = f.b.ins().ushr_imm(c, 56);
            let vmb = f.b.create_block();
            let sendb = f.b.create_block();
            let immb = f.b.create_block();
            let objb = f.b.create_block();
            // A number for the arithmetic and the comparisons (kind 1): a
            // SmallInteger or a SmallFloat is the VM's.
            let is1 = f.b.ins().icmp_imm(IntCC::Equal, kind, 1);
            let si = f.b.ins().band_imm(rcv, 1);
            let low = f.b.ins().band_imm(rcv, 3);
            let sf = f.b.ins().icmp_imm(IntCC::Equal, low, 2);
            let num = if k.flags & LOWER_BROKEN_SEND_NUMBER != 0 { sf } else {
                let sib = f.b.ins().icmp_imm(IntCC::NotEqual, si, 0);
                f.b.ins().bor(sib, sf)
            };
            let numvm = f.b.ins().band(is1, num);
            f.b.ins().brif(numvm, vmb, &[], immb, &[]);
            f.b.switch_to_block(immb);
            let t = f.b.ins().band_imm(rcv, k.tag_mask);
            f.b.ins().brif(t, sendb, &[], objb, &[]);
            f.b.switch_to_block(objb);
            let h = f.header(rcv);
            let cls = f.b.ins().band_imm(h, k.class_mask);
            let t1 = {
                let a1 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_float);
                let b1 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_lpi);
                let c1 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_lni);
                let ab = f.b.ins().bor(a1, b1);
                f.b.ins().bor(ab, c1)
            };
            let t2 = {
                let a2 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_array);
                let b2 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_bytearray);
                f.b.ins().bor(a2, b2)
            };
            let t3 = f.b.ins().icmp_imm(IntCC::Equal, cls, k.cls_blockclosure);
            let is2 = f.b.ins().icmp_imm(IntCC::Equal, kind, 2);
            let t23 = f.b.ins().select(is2, t2, t3);
            let takes = f.b.ins().select(is1, t1, t23);
            f.b.ins().brif(takes, vmb, &[], sendb, &[]);
            f.b.switch_to_block(vmb);
            let z = f.c(0);
            f.tail(ids.sh.special, f.fp, f.hdr, a, b, z);
            f.b.switch_to_block(sendb);
            f.incr(k.w_nspecial_sends);
            let sel = f.b.ins().band_imm(c, 0xFFFF_FFFF);
            let n8 = f.b.ins().ishl_imm(next, 8);
            let bw = f.b.ins().bor_imm(n8, 1);
            let r0 = f.b.ins().ushr_imm(c, 32);
            let ri = f.b.ins().band_imm(r0, (1 << 22) - 1);
            let rhi = f.b.ins().ishl_imm(ri, 32);
            let d8 = f.b.ins().ishl_imm(d, 8);
            // The broken variant: one argument fewer for the send (the
            // receiver read from the argument's slot).
            let sargc = if k.flags & LOWER_BROKEN_SEND_WRONG_ARGC != 0 {
                let pos = f.b.ins().icmp_imm(IntCC::NotEqual, argc, 0);
                let m1 = f.b.ins().iadd_imm(argc, -1);
                f.b.ins().select(pos, m1, argc)
            } else { argc };
            let lo = f.b.ins().bor(d8, sargc);
            let cw = f.b.ins().bor(rhi, lo);
            send_helper(&mut f, ids, sel, bw, cw);
        });
    }
    // The iPhone's speed on `walk`, part 2: the shared half of a primitive
    // method's activation (its primitive by the VM's `primitiveSend`, then
    // the caller's resume point), so the activation itself holds no
    // ordinary call. fp the top operand's address (sp), a the caller's fp,
    // b the method | argc << 56, c resume << 32 | pc << 8 | length, with the
    // primitive's number in bits 54 to 63.
    def!(ids.sh.prim, |f, a, b, c| {
        let p0 = f.b.ins().ushr_imm(c, 8);
        let pc = f.b.ins().band_imm(p0, (1 << 24) - 1);
        let len = f.b.ins().band_imm(c, 255);
        let prim = f.b.ins().ushr_imm(c, 54);
        let argc = f.b.ins().ushr_imm(b, 56);
        let m = f.b.ins().band_imm(b, (1i64 << 56) - 1);
        let p16 = f.b.ins().ishl_imm(prim, 16);
        let l8 = f.b.ins().ishl_imm(len, 8);
        let x0 = f.b.ins().bor(p16, l8);
        let x = f.b.ins().bor(x0, argc);
        let sp = f.fp;
        let r = f.vt(VT_PRIM, &[f.s, pc, sp, a, f.hdr, m, x], true);
        f.kgo(r);
        let r0 = f.b.ins().ushr_imm(c, 32);
        let ri = f.b.ins().band_imm(r0, (1 << 22) - 1);
        let (fnv, rpc) = f.resume_entry(ri);
        let ao = f.b.ins().ishl_imm(argc, 3);
        let rp = f.b.ins().isub(sp, ao);
        let v = f.ld(rp, 0);
        let z = f.c(0);
        f.tail_ind(fnv, a, f.hdr, v, rpc, z);
    });
    // The send after its poll and its count: the probe, the lookup, the
    // native activation or the VM's send.
    def!(ids.sh.send_rest, |f, a, b, c| {
        let next = f.b.ins().ushr_imm(b, 8);
        let len = f.b.ins().band_imm(b, 255);
        let argc = f.b.ins().band_imm(c, 255);
        let d0 = f.b.ins().ushr_imm(c, 8);
        let d = f.b.ins().band_imm(d0, (1 << 24) - 1);
        let sp = sp_at(&mut f, d);
        let ao = f.b.ins().ishl_imm(argc, 3);
        let rp = f.b.ins().isub(sp, ao);
        let rcv = f.ld(rp, 0);
        let cls = f.classof(rcv);
        let cache = f.ld(f.s, k.w_cache);
        let s4 = f.b.ins().ushr_imm(a, 4);
        let mixed = f.b.ins().bxor(s4, cls);
        let idx = f.b.ins().band_imm(mixed, k.cache_entries - 1);
        let off = f.b.ins().imul_imm(idx, k.cache_stride);
        let e = f.b.ins().iadd(cache, off);
        let ecls = f.ld(e, k.cache_cls);
        let esel = f.ld(e, k.cache_sel);
        let c1 = f.b.ins().icmp(IntCC::Equal, ecls, cls);
        let c2 = f.b.ins().icmp(IntCC::Equal, esel, a);
        let hit = f.b.ins().band(c1, c2);
        let hitb = f.b.create_block();
        let missb = f.b.create_block();
        let have = f.b.create_block();
        f.b.append_block_param(have, I);
        f.b.ins().brif(hit, hitb, &[], missb, &[]);
        f.b.switch_to_block(hitb);
        let m1 = f.ld(e, k.cache_method);
        f.b.ins().jump(have, &[m1.into()]);
        f.b.switch_to_block(missb);
        let m2 = f.vt(VT_LOOKUP, &[f.s, cls, a], true);
        f.b.ins().jump(have, &[m2.into()]);
        f.b.switch_to_block(have);
        let m = f.b.block_params(have)[0];
        let ntab = f.ld(f.s, k.w_ntab);
        let line = f.b.ins().iadd(ntab, m);
        let act = f.ld(line, 0);
        let native = f.b.create_block();
        let slow = f.b.create_block();
        f.b.ins().brif(act, native, &[], slow, &[]);
        f.b.switch_to_block(slow);
        let l8 = f.b.ins().ishl_imm(len, 8);
        let al = f.b.ins().bor(argc, l8);
        let r = f.vt(VT_SEND_SLOW, &[f.s, next, sp, f.fp, f.hdr, a, al, m], true);
        // The iPhone's speed on `walk`, part 2: "go on" (1) after a
        // primitive the VM ran in this frame: the send's resume point, as a
        // primitive method's activation takes it.
        let gob = f.b.create_block();
        let other = f.b.create_block();
        f.b.set_cold_block(other);
        let is1 = f.b.ins().icmp_imm(IntCC::Equal, r, 1);
        f.b.ins().brif(is1, gob, &[], other, &[]);
        f.b.switch_to_block(gob);
        let ri = f.b.ins().ushr_imm(c, 32);
        let (fnv, rpc) = f.resume_entry(ri);
        let v = f.ld(rp, 0);
        let z = f.c(0);
        f.tail_ind(fnv, f.fp, f.hdr, v, rpc, z);
        f.b.switch_to_block(other);
        let out = f.b.create_block();
        let back = f.b.create_block();
        f.b.ins().brif(r, out, &[], back, &[]);
        f.b.switch_to_block(back);
        f.b.ins().return_(&[]);
        f.b.switch_to_block(out);
        f.kout(r);
        f.b.switch_to_block(native);
        f.incr(k.w_nsends);
        let ri = f.b.ins().ushr_imm(c, 32);
        let rhi = f.b.ins().ishl_imm(ri, 32);
        let c6 = f.b.ins().bor(rhi, b);
        f.tail_ind(act, rp, f.hdr, f.fp, m, c6);
    });
    // a the value, b the pc after the return, c the depth.
    def!(ids.sh.ret_slow, |f, a, b, c| {
        let sp = sp_at(&mut f, c);
        let r = f.vt(VT_RET, &[f.s, b, sp, f.fp, f.hdr, a], true);
        f.out_or_return(r);
    });
    // The second word is the caller's sp; a the caller's fp, b the method,
    // c resume << 32 | pc << 8 | length.
    def!(ids.sh.overflow, |f, a, b, c| {
        let p0 = f.b.ins().ushr_imm(c, 8);
        let pc = f.b.ins().band_imm(p0, (1 << 24) - 1);
        let len = f.b.ins().band_imm(c, 255);
        let r = f.vt(VT_OVERFLOW, &[f.s, pc, f.fp, a, f.hdr, b, len], true);
        f.out_or_return(r);
    });
    // A block activation that does not fit: the VM's own special send.
    // fp the closure's slot, a the caller's fp, c resume << 32 | pc << 8 | argc.
    def!(ids.sh.block_fallback, |f, a, b, c| {
        let n = f.b.ins().band_imm(c, 255);
        let p0 = f.b.ins().ushr_imm(c, 8);
        let pc = f.b.ins().band_imm(p0, (1 << 24) - 1);
        let no = f.b.ins().ishl_imm(n, 3);
        let sp = f.b.ins().iadd(f.fp, no);
        let ix = f.b.ins().iadd_imm(n, k.op_value - k.op_add);
        let i8v = f.b.ins().ishl_imm(ix, 8);
        let x = f.b.ins().bor(i8v, n);
        let r = f.vt(VT_SPECIAL, &[f.s, pc, sp, a, f.hdr, x], true);
        f.kgo(r);
        let ri = f.b.ins().ushr_imm(c, 32);
        let (fnv, rpc) = f.resume_entry(ri);
        let v = f.ld(f.fp, 0);
        let z = f.c(0);
        f.tail_ind(fnv, a, f.hdr, v, rpc, z);
    });
    // a the object, b the value (or its header), c the packed word
    // (next, the slot, dn, the site).
    for (id, slot) in [(ids.sh.store_barriers, VT_STORE_BARRIERS), (ids.sh.store_conflict, VT_STORE_CONFLICT)] {
        def!(id, |f, a, b, c| {
            let (pc, i, dn, site) = unpack(&mut f, c);
            f.vt(slot, &[f.s, a, i, b, site], false);
            continue_cold(&mut f, pc, dn);
        });
    }
    def!(ids.sh.remember, |f, a, b, c| {
        let (pc, _i, dn, site) = unpack(&mut f, c);
        f.vt(VT_REMEMBER, &[f.s, a, b, site], false);
        continue_cold(&mut f, pc, dn);
    });
    // Inlined sends, part 1b: the way out of an inlined body. fp and hdr the
    // callee's frame just written, a the packed word (the callee's pc, its
    // depth there, -, the cause). The VM continues the callee's frame (its
    // own code or the interpreter); never "go on".
    if let Some(out) = ids.sh.inline_out {
        def!(out, |f, a, b, c| {
            let (pc, d, _dn, cause) = unpack(&mut f, a);
            let sp = sp_at(&mut f, d);
            let r = f.vt(VT_INLINE_OUT, &[f.s, pc, sp, f.fp, f.hdr, cause], true);
            f.out_or_return(r);
        });
    }
    Ok(())
}

fn define_activation(module: &mut dyn Module, g: &Gen, ids: &Ids, p: &Plan, ctx: &mut Context, fctx: &mut FunctionBuilderContext) -> Result<(), Fail> {
    let k = &g.k;
    let m = &p.m;
    let (mut f, [a, b, c]) = start(ctx, fctx, module, g, ids);
    let entry = if p.is_hot(0) { ids.hot[p.k][&0] } else { ids.cold[p.k] };
    if m.is_block {
        // fp the closure's slot, hdr the caller's header, a the caller's fp,
        // b the closure, c resume << 32 | pc << 8 | argument count.
        let n = f.b.ins().band_imm(c, 255);
        let okn = f.b.ins().icmp_imm(IntCC::Equal, n, m.argc);
        let end = f.ld(f.s, k.w_stackend);
        let lim = f.b.ins().iadd_imm(f.fp, (m.argc + m.temps + k.hw + m.max_stack + 1) * 8);
        let room = f.b.ins().icmp(IntCC::UnsignedLessThan, lim, end);
        let ok = f.b.ins().band(okn, room);
        let slow = f.cold();
        f.guard(ok, slow);
        f.in_cold(slow, |me| me.tail(ids.sh.block_fallback, me.fp, me.hdr, a, b, c));
        let rcv = f.slot_c(b, k.closure_receiver);
        f.st(rcv, f.fp, 0);
        for i in 0..m.copied {
            let v = f.slot_c(b, k.closure_size + i);
            f.st(v, f.fp, (1 + m.argc + i) * 8);
        }
        let nilv = f.c(k.nilv);
        for i in m.copied..(m.temps - 1) { f.st(nilv, f.fp, (1 + m.argc + i) * 8); }
        f.st(b, f.fp, (m.argc + m.temps) * 8);
        let h = f.b.ins().iadd_imm(f.fp, (1 + m.argc + m.temps) * 8);
        let mth = f.slot_c(b, k.closure_method);
        frame_header(&mut f, h, mth, a, c);
        f.incr(k.w_closure_activations);
        let z = f.c(0);
        f.tail(entry, f.fp, h, z, z, z);
    } else if m.primitive != 0 && (m.primitive < k.act_prim_first || m.primitive > k.act_prim_last) {
        // The iPhone's speed on `walk`, part 2: the primitive's number and
        // argc into the words `k_prim` reads, and one tail call.
        assert!(m.primitive < 1024 && m.argc < 256);
        let sp = f.b.ins().iadd_imm(f.fp, m.argc * 8);
        let bb = f.b.ins().bor_imm(b, m.argc << 56);
        let cc = f.b.ins().bor_imm(c, m.primitive << 54);
        if k.flags & LOWER_ALLOC_PRIMS != 0 && matches!((m.primitive, m.argc), (3, 1) | (4, 0)) {
            // Inlined sends, part 4, step 4: `basicNew` and `basicNew:`.
            f.alloc_prim(m.primitive, a, c, |me| me.tail(ids.sh.prim, sp, me.hdr, a, bb, cc));
        } else if k.flags & LOWER_PRIM_FORMS != 0 && F::has_prim_form(m.primitive, m.argc) {
            // Inlined sends, part 3, step 2: the primitive's own form; any
            // check that fails, `k_prim` as below.
            f.prim_form(m.primitive, a, c, |me| me.tail(ids.sh.prim, sp, me.hdr, a, bb, cc));
        } else {
            f.tail(ids.sh.prim, sp, f.hdr, a, bb, cc);
        }
    } else if m.primitive != 0 {
        // An activation primitive: the VM's invoke; when it answers "go on",
        // the caller's resume point.
        let p0 = f.b.ins().ushr_imm(c, 8);
        let pc = f.b.ins().band_imm(p0, (1 << 24) - 1);
        let len = f.b.ins().band_imm(c, 255);
        let l8 = f.b.ins().ishl_imm(len, 8);
        let al = f.b.ins().bor_imm(l8, m.argc);
        let sp = f.b.ins().iadd_imm(f.fp, m.argc * 8);
        let r = f.vt(VT_INVOKE, &[f.s, pc, sp, a, f.hdr, b, al], true);
        f.kgo(r);
        let ri = f.b.ins().ushr_imm(c, 32);
        let (fnv, rpc) = f.resume_entry(ri);
        let v = f.ld(f.fp, 0);
        let z = f.c(0);
        f.tail_ind(fnv, a, f.hdr, v, rpc, z);
    } else {
        let h = f.b.ins().iadd_imm(f.fp, (1 + m.argc + m.temps) * 8);
        let lim = f.b.ins().iadd_imm(h, (k.hw + m.max_stack) * 8);
        let end = f.ld(f.s, k.w_stackend);
        let room = f.b.ins().icmp(IntCC::UnsignedLessThan, lim, end);
        let slow = f.cold();
        f.guard(room, slow);
        f.in_cold(slow, |me| {
            let sp = me.b.ins().iadd_imm(me.fp, m.argc * 8);
            me.tail(ids.sh.overflow, sp, me.hdr, a, b, c);
        });
        if m.temps > 0 {
            let nilv = f.c(k.nilv);
            for i in 0..m.temps { f.st(nilv, f.fp, (1 + m.argc + i) * 8); }
        }
        frame_header(&mut f, h, b, a, c);
        let z = f.c(0);
        f.tail(entry, f.fp, h, z, z, z);
    }
    finish(f, g);
    module.define_function(ids.act[p.k], ctx).map_err(fail_of)?;
    record_stores(module, ids.act[p.k], ctx, g.k.flags);
    module.clear_context(ctx);
    Ok(())
}

/// The frame's header words (rule 1): the method, the caller's pc, fp and
/// header as tagged offsets, an empty context word.
fn frame_header(f: &mut F, h: Value, method: Value, caller_fp: Value, c: Value) {
    let k = f.k;
    let base = f.ld(f.s, k.w_stackbase);
    f.st(method, h, k.f_method * 8);
    let p0 = f.b.ins().ushr_imm(c, 8);
    let pc = f.b.ins().band_imm(p0, (1 << 24) - 1);
    let tag = |f: &mut F, n: Value| {
        let s1 = f.b.ins().ishl_imm(n, 1);
        f.b.ins().bor_imm(s1, 1)
    };
    let tpc = tag(f, pc);
    f.st(tpc, h, k.f_caller_pc * 8);
    let df = f.b.ins().isub(caller_fp, base);
    let wf = f.b.ins().sshr_imm(df, 3);
    let tf = tag(f, wf);
    f.st(tf, h, k.f_caller_fp * 8);
    let dh = f.b.ins().isub(f.hdr, base);
    let wh = f.b.ins().sshr_imm(dh, 3);
    let th = tag(f, wh);
    f.st(th, h, k.f_caller_hdr * 8);
    let ec = f.c(k.empty_context);
    f.st(ec, h, k.f_context * 8);
}

/// A hot function entered at `entry` (Some) or the cold function (None).
fn define_body(
    module: &mut dyn Module, g: &Gen, ids: &Ids, p: &Plan, entry: Option<i64>, ctx: &mut Context,
    fctx: &mut FunctionBuilderContext,
) -> Result<(), Fail> {
    let k = &g.k;
    let m = &p.m;
    let (mut f, [a, b, _c]) = start(ctx, fctx, module, g, ids);
    let region: BTreeSet<i64> = match entry {
        Some(e) => p.region(e),
        None => m.ins.iter().filter(|i| i.depth >= 0).map(|i| i.offset).collect(),
    };
    let mut blk = HashMap::new();
    for &pc in &region { blk.insert(pc, f.b.create_block()); }
    let x: Vec<Variable> = (0..m.max_stack.max(1)).map(|_| f.b.declare_var(I)).collect();
    let z = f.c(0);
    for v in &x { f.b.def_var(*v, z); }
    let bd = Body { p, region, blk, x, is_cold: entry.is_none() };
    let load_operands = |f: &mut F, bd: &Body, d: i64| {
        for i in 0..d {
            let v = if k.flags & LOWER_BROKEN_WRONG_RELOAD != 0 { f.c(7 << 1 | 1) } else { f.ld(f.hdr, (k.hw + i) * 8) };
            f.setx(bd, i, v);
        }
    };
    match entry {
        Some(e) => {
            // Every way in passes the top operand in `a`.
            let d = p.depth_at(e).unwrap();
            load_operands(&mut f, &bd, d - 1);
            if d > 0 { f.setx(&bd, d - 1, a); }
            f.b.ins().jump(bd.blk[&e], &[]);
        }
        None => {
            let trap = f.b.create_block();
            let mut entries = Vec::new();
            let mut calls = Vec::new();
            for pc in 0..m.code_len.max(1) {
                match p.depth_at(pc) {
                    Some(d) => {
                        let eb = f.b.create_block();
                        entries.push((eb, pc, d));
                        calls.push(f.b.func.dfg.block_call(eb, &[]));
                    }
                    None => calls.push(f.b.func.dfg.block_call(trap, &[])),
                }
            }
            let def = f.b.func.dfg.block_call(trap, &[]);
            let jt = f.b.create_jump_table(JumpTableData::new(def, &calls));
            let b32 = f.b.ins().ireduce(types::I32, b);
            f.b.ins().br_table(b32, jt);
            f.b.switch_to_block(trap);
            f.b.set_cold_block(trap);
            f.b.ins().trap(cranelift_codegen::ir::TrapCode::unwrap_user(2));
            for (eb, pc, d) in entries {
                f.b.switch_to_block(eb);
                load_operands(&mut f, &bd, d);
                f.b.ins().jump(bd.blk[&pc], &[]);
            }
        }
    }
    for i in m.ins.iter().filter(|i| bd.region.contains(&i.offset)) {
        f.b.switch_to_block(bd.blk[&i.offset]);
        f.instruction(&bd, i);
    }
    finish(f, g);
    let id = match entry { Some(e) => ids.hot[p.k][&e], None => ids.cold[p.k] };
    if let Err(e) = module.define_function(id, ctx) {
        if std::env::var("KAJO_LOWER_IR").is_ok() { eprintln!("{}", ctx.func.display()); }
        return Err(fail_of(e));
    }
    record_stores(module, id, ctx, g.k.flags);
    module.clear_context(ctx);
    Ok(())
}

/// Part 2c, step 0 (docs/modules/native-tier-compile.md): why a part of
/// the lowering failed. A method's own failure (its plan's panic, its
/// function refused by the code generator) declines its group and the rest
/// of the batch stands; the batch's (a shared function, a table, a full
/// region) ends the compile with the reason.
pub enum Fail {
    Method(String),
    Batch(String),
}

/// A module's error as a `Fail`: an allocation (the provider's full region)
/// is the batch's, everything else the function's.
fn fail_of(e: ModuleError) -> Fail {
    match e {
        ModuleError::Allocation { err } => Fail::Batch(format!("an allocation failed: {err}")),
        other => Fail::Method(format!("{other}")),
    }
}

/// A batch's own error, for the table and descriptor steps.
fn batch(what: &str) -> impl Fn(ModuleError) -> String + '_ { move |e| format!("{what}: {e}") }

/// A function of a declined group that was not defined: a trap, so the
/// group's other functions and its resume entries name defined code. No
/// line ever names the group.
fn define_stub(module: &mut dyn Module, g: &Gen, id: FuncId, ctx: &mut Context, fctx: &mut FunctionBuilderContext) -> Result<(), String> {
    ctx.func.signature = g.ksig.clone();
    {
        let mut b = FunctionBuilder::new(&mut ctx.func, fctx);
        let e = b.create_block();
        b.append_block_params_for_function_params(e);
        b.switch_to_block(e);
        b.ins().trap(cranelift_codegen::ir::TrapCode::unwrap_user(4));
        b.seal_all_blocks();
        b.finalize(g.frontend);
    }
    module.define_function(id, ctx).map_err(|e| format!("a declined group's stub: {e}"))?;
    module.clear_context(ctx);
    Ok(())
}

/// One step of a group's lowering, its panic (a planning invariant that did
/// not hold for this method) a method's failure.
fn caught(f: impl FnOnce() -> Result<(), Fail>) -> Result<(), Fail> {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
        Ok(r) => r,
        Err(payload) => Err(Fail::Method(panic_text(&payload))),
    }
}

/// A caught panic's message.
pub(crate) fn panic_text(payload: &Box<dyn std::any::Any + Send>) -> String {
    payload.downcast_ref::<String>().cloned()
        .or_else(|| payload.downcast_ref::<&str>().map(|s| s.to_string()))
        .unwrap_or_else(|| "a panic with no message".into())
}

fn put64(v: &mut [u8], at: usize, x: u64) { v[at..at + 8].copy_from_slice(&x.to_le_bytes()); }
fn put32(v: &mut [u8], at: usize, x: u32) { v[at..at + 4].copy_from_slice(&x.to_le_bytes()); }


pub struct Lowered {
    pub module_data: DataId,
    pub methods: usize,
    pub groups: usize,
    pub declined: usize,
    pub resume_points: usize,
    pub functions: usize,
    /// "name: reason" for each method declined (review F3).
    pub reasons: Vec<String>,
    /// The store table (`LOWER_STORE_TABLE`), empty without the flag.
    pub stores: String,
}

/// The code generator for `triple` (for example `aarch64-apple-darwin`,
/// `arm64-apple-ios18.0`, `aarch64-unknown-linux-gnu`), or the reason
/// there is none.
pub fn target(triple: &str, flags: u64) -> Result<OwnedTargetIsa, String> { target_for(triple, flags, true) }

/// `target`, position independent for an object file (`pic`) or not for
/// code in memory (cranelift-jit takes `is_pic` on x86-64 only; the native
/// tier's part 2a, memory.rs). In memory a libcall is never colocated, as
/// cranelift-jit's own builder sets it: its symbol may lie anywhere.
pub fn target_for(triple: &str, flags: u64, pic: bool) -> Result<OwnedTargetIsa, String> {
    let mut fb = settings::builder();
    let set = |fb: &mut settings::Builder, n: &str, v: &str| fb.set(n, v).map_err(|e| format!("the code generator's setting {n}: {e}"));
    set(&mut fb, "opt_level", "speed")?;
    set(&mut fb, "is_pic", if pic { "true" } else { "false" })?;
    if !pic { set(&mut fb, "use_colocated_libcalls", "false")?; }
    set(&mut fb, "preserve_frame_pointers", "false")?;
    set(&mut fb, "enable_verifier", if flags & LOWER_VERIFY != 0 { "true" } else { "false" })?;
    if !triple.starts_with("aarch64") && !triple.starts_with("arm64") {
        return Err(format!("the lowering is written for arm64, not {triple}"));
    }
    // A name the library cannot parse is its panic; here it is a refusal.
    let b = std::panic::catch_unwind(|| isa::lookup_by_name(triple))
        .map_err(|_| format!("no code generator for {triple}"))?
        .map_err(|e| format!("no code generator for {triple}: {e}"))?;
    b.finish(settings::Flags::new(fb)).map_err(|e| format!("no code generator for {triple}: {e}"))
}

/// Every method of the facts into `module`, with the tables and the
/// descriptor. Part 2c, step 0 (docs/modules/native-tier-compile.md): a
/// group whose lowering fails is declined with its reason (`reasons`,
/// "name: the lowering failed: why") and the rest stands; what fails the
/// batch (a shared function, a table, an allocation the provider refused)
/// is the answer's error.
pub fn lower_all(module: &mut dyn Module, k: K, methods: Vec<Method>) -> Result<Lowered, String> {
    STORES.with(|s| s.borrow_mut().clear());
    let mut ksig = Signature::new(CallConv::Tail);
    for _ in 0..6 { ksig.params.push(AbiParam::new(I)); }

    // The groups (AOT 1's rule): one per content hash, sorted.
    let total = methods.len();
    let mut declined = 0;
    let mut reasons = Vec::new();
    let mut groups: HashMap<(u64, u64), Method> = HashMap::new();
    let mut of_hash: HashMap<(u64, u64), usize> = HashMap::new();
    for m in methods {
        if let Some(why) = decline_reason(&m, &k) {
            declined += 1;
            reasons.push(format!("{}: {why}", m.name));
            continue;
        }
        *of_hash.entry((m.h0, m.h1)).or_insert(0) += 1;
        groups.entry((m.h0, m.h1)).or_insert(m);
    }
    let mut sorted: Vec<Method> = groups.into_values().collect();
    sorted.sort_by_key(|m| (m.h0, m.h1));
    let mut plans = Vec::new();
    // The native tier's core, part 2: this unit's range of the one resume
    // table starts at `RESUME_BASE` (0 for a module alone).
    let resume_base = k.raw("RESUME_BASE") as usize;
    let unit = k.raw("UNIT");
    let mut next_resume = resume_base;
    for (i, m) in sorted.into_iter().enumerate() {
        let p = Plan::new(i, m, next_resume, &k);
        next_resume += p.resume.len();
        plans.push(p);
    }
    let cc = module.isa().default_call_conv();
    let frontend = module.isa().frontend_config();
    let g = Gen { k, plans, ksig, cc, frontend };

    let local = |module: &mut dyn Module, name: String| -> Result<FuncId, String> {
        module.declare_function(&name, Linkage::Local, &g.ksig).map_err(|e| format!("declaring {name}: {e}"))
    };
    let sh = Shared {
        send_rest: local(module, "k_send_rest".into())?, poll_send: local(module, "k_poll_send".into())?,
        ret_slow: local(module, "k_ret_slow".into())?, overflow: local(module, "k_overflow".into())?,
        block_fallback: local(module, "k_block_fallback".into())?, special: local(module, "k_special".into())?,
        exec: local(module, "k_exec".into())?, fail: local(module, "k_fail".into())?,
        poll_jump: local(module, "k_poll_jump".into())?,
        store_barriers: local(module, "k_store_barriers".into())?,
        store_conflict: local(module, "k_store_conflict".into())?, remember: local(module, "k_remember".into())?,
        send: if g.k.flags & LOWER_COLD_SEND_HELPER != 0 { Some(local(module, "k_send".into())?) } else { None },
        prim: local(module, "k_prim".into())?,
        inline_out: if g.k.flags & LOWER_INLINE != 0 { Some(local(module, "k_inline_out".into())?) } else { None },
        special_send: if g.k.flags & LOWER_SPECIAL_SENDS != 0 { Some(local(module, "k_special_send".into())?) } else { None },
    };
    let resume = module.declare_data("kajo_resume", Linkage::Local, false, false).map_err(batch("declaring kajo_resume"))?;
    let mut ids = Ids { act: vec![], hot: vec![], cold: vec![], sh, resume };
    for p in &g.plans {
        ids.act.push(local(module, format!("kn_A{}", p.k))?);
        ids.cold.push(local(module, format!("kn_C{}", p.k))?);
        let mut h = HashMap::new();
        for &pc in &p.hot { h.insert(pc, local(module, format!("kn_R{}_{}", p.k, pc))?); }
        ids.hot.push(h);
    }

    let mut ctx = Context::new();
    let mut fctx = FunctionBuilderContext::new();
    let mut functions = if ids.sh.send.is_some() { 13 } else { 12 } + if ids.sh.inline_out.is_some() { 1 } else { 0 }
        + if ids.sh.special_send.is_some() { 1 } else { 0 };
    match caught(|| define_shared(module, &g, &ids, &mut ctx, &mut fctx)) {
        Ok(()) => {}
        Err(Fail::Batch(why)) | Err(Fail::Method(why)) => return Err(format!("the shared functions: {why}")),
    }
    // A group's functions in order: its activation, its hot functions, its
    // cold one. A failure declines the group; the functions it did not
    // define become traps (`define_stub`).
    let mut failed = vec![false; g.plans.len()];
    for p in &g.plans {
        let mut fns = vec![ids.act[p.k]];
        for pc in &p.hot { fns.push(ids.hot[p.k][pc]); }
        fns.push(ids.cold[p.k]);
        let mut done = 0;
        let mut r = caught(|| define_activation(module, &g, &ids, p, &mut ctx, &mut fctx));
        if r.is_ok() {
            done = 1;
            for &pc in &p.hot {
                r = caught(|| define_body(module, &g, &ids, p, Some(pc), &mut ctx, &mut fctx));
                if r.is_err() { break; }
                done += 1;
            }
        }
        if r.is_ok() {
            r = caught(|| define_body(module, &g, &ids, p, None, &mut ctx, &mut fctx));
            if r.is_ok() { done += 1; }
        }
        functions += 2 + p.hot.len();
        match r {
            Ok(()) => {}
            Err(Fail::Batch(why)) => return Err(why),
            Err(Fail::Method(why)) => {
                failed[p.k] = true;
                let n = of_hash.get(&(p.m.h0, p.m.h1)).copied().unwrap_or(1);
                declined += n;
                reasons.push(format!("{}: the lowering failed: {why}", p.m.name));
                ctx.clear();
                fctx = FunctionBuilderContext::new();
                for &id in &fns[done..] { define_stub(module, &g, id, &mut ctx, &mut fctx)?; }
            }
        }
    }

    // Inlined sends, part 1b: what was inlined into each group that stands,
    // by its hash (the publisher records the callees as the group's
    // dependencies), and why each other guess was not.
    if g.k.flags & LOWER_INLINE != 0 {
        for p in g.plans.iter().filter(|p| !failed[p.k]) {
            for (j, c) in p.m.inl.iter().enumerate() {
                let sites = p.inline_at.values().filter(|&&x| x == j).count();
                if sites > 0 {
                    reasons.push(format!("inline: {} {} {} {sites}", p.m.h0, p.m.h1, c.oop));
                } else {
                    let why = inline_reason(c).unwrap_or("no plain send of its selector");
                    reasons.push(format!("inline-no: {} {} {} {}", p.m.h0, p.m.h1, c.oop, why.replace(' ', "_")));
                }
            }
        }
    }

    // kajo_enter(s, fn, fp, hdr, v, pc), in the C convention.
    let mut esig = Signature::new(cc);
    for _ in 0..6 { esig.params.push(AbiParam::new(I)); }
    let enter = module.declare_function("kajo_enter", Linkage::Local, &esig).map_err(batch("declaring kajo_enter"))?;
    ctx.func.signature = esig;
    {
        let mut b = FunctionBuilder::new(&mut ctx.func, &mut fctx);
        let e = b.create_block();
        b.append_block_params_for_function_params(e);
        b.switch_to_block(e);
        let p: Vec<Value> = b.block_params(e).to_vec();
        let sig = b.import_signature(g.ksig.clone());
        let z = b.ins().iconst(I, 0);
        b.ins().call_indirect(sig, p[1], &[p[0], p[2], p[3], p[4], p[5], z]);
        b.ins().return_(&[]);
        b.seal_all_blocks();
        b.finalize(g.frontend);
    }
    module.define_function(enter, &mut ctx).map_err(batch("kajo_enter"))?;
    record_stores(module, enter, &ctx, g.k.flags);
    module.clear_context(&mut ctx);

    // The tables and the descriptor (Emitter.tables). A declined group's
    // resume entries stay in the range (they name its traps); it has no
    // group record.
    let mut desc = DataDescription::new();
    let resume_count = next_resume - resume_base;
    let mut bytes = vec![0u8; resume_count.max(1) * RESUME_STRIDE];
    let mut relocs = Vec::new();
    for p in &g.plans {
        for (i, &pc) in p.resume.iter().enumerate() {
            let at = (p.first_resume + i - resume_base) * RESUME_STRIDE;
            put32(&mut bytes, at + RESUME_PC, pc as u32);
            put32(&mut bytes, at + RESUME_DEPTH, p.depth_at(pc).unwrap_or(0) as u32);
            relocs.push((at, if p.is_hot(pc) { ids.hot[p.k][&pc] } else { ids.cold[p.k] }));
        }
    }
    desc.define(bytes.into_boxed_slice());
    desc.set_align(8);
    for (at, id) in relocs {
        let r = module.declare_func_in_data(id, &mut desc);
        desc.write_function_addr((at + RESUME_FN) as u32, r);
    }
    module.define_data(ids.resume, &desc).map_err(batch("the resume table"))?;

    let group_data = module.declare_data("kajo_groups", Linkage::Local, false, false).map_err(batch("declaring kajo_groups"))?;
    let mut gdesc = DataDescription::new();
    let kept: Vec<&Plan> = g.plans.iter().filter(|p| !failed[p.k]).collect();
    let mut gbytes = vec![0u8; kept.len().max(1) * GROUP_STRIDE];
    let mut tables = Vec::new();
    for (slot, p) in kept.iter().enumerate() {
        let n = p.m.code_len.max(1) as usize;
        let mut rx = vec![0u8; n * 4];
        for pc in 0..n { put32(&mut rx, pc * 4, u32::MAX); }
        for (i, &pc) in p.resume.iter().enumerate() { put32(&mut rx, pc as usize * 4, (p.first_resume + i) as u32); }
        let mut dp = vec![0xffu8; n * 2];
        for i in p.m.ins.iter().filter(|i| i.depth >= 0) {
            dp[i.offset as usize * 2..i.offset as usize * 2 + 2].copy_from_slice(&(i.depth as i16).to_le_bytes());
        }
        let rxid = module.declare_data(&format!("RX{}", p.k), Linkage::Local, false, false).map_err(batch("declaring a rx table"))?;
        let mut d1 = DataDescription::new();
        d1.define(rx.into_boxed_slice());
        d1.set_align(4);
        module.define_data(rxid, &d1).map_err(batch("a rx table"))?;
        let dpid = module.declare_data(&format!("DP{}", p.k), Linkage::Local, false, false).map_err(batch("declaring a depth table"))?;
        let mut d2 = DataDescription::new();
        d2.define(dp.into_boxed_slice());
        d2.set_align(2);
        module.define_data(dpid, &d2).map_err(batch("a depth table"))?;
        let at = slot * GROUP_STRIDE;
        put_group_words(&mut gbytes, at, p.m.h0, p.m.h1, p.m.code_len as u64, unit);
        tables.push((at, rxid, dpid));
    }
    gdesc.define(gbytes.into_boxed_slice());
    gdesc.set_align(8);
    for (p, (at, rxid, dpid)) in kept.iter().zip(tables) {
        let ra = module.declare_func_in_data(ids.act[p.k], &mut gdesc);
        gdesc.write_function_addr((at + GROUP_ACTIVATE) as u32, ra);
        let rc = module.declare_func_in_data(ids.cold[p.k], &mut gdesc);
        gdesc.write_function_addr((at + GROUP_COLD) as u32, rc);
        let g1 = module.declare_data_in_data(rxid, &mut gdesc);
        gdesc.write_data_addr((at + GROUP_RX) as u32, g1, 0);
        let g2 = module.declare_data_in_data(dpid, &mut gdesc);
        gdesc.write_data_addr((at + GROUP_DEPTH) as u32, g2, 0);
    }
    module.define_data(group_data, &gdesc).map_err(batch("the group table"))?;

    let module_data = module.declare_data("kajo_native_module", Linkage::Export, false, false)
        .map_err(batch("declaring kajo_native_module"))?;
    let mut mdesc = DataDescription::new();
    let mut mb = vec![0u8; MODULE_SIZE];
    put_module_words(&mut mb, g.k.raw("MAGIC"), g.k.raw("FORMAT_VERSION"), (g.k.raw("LAYOUT_HASH0"), g.k.raw("LAYOUT_HASH1")),
                     (g.k.nilv as u64, g.k.truev as u64, g.k.falsev as u64), kept.len() as u64, resume_count as u64,
                     (total - declined) as u64, declined as u64, resume_base as u64, unit);
    mdesc.define(mb.into_boxed_slice());
    mdesc.set_align(8);
    let gg = module.declare_data_in_data(group_data, &mut mdesc);
    mdesc.write_data_addr(MOD_GROUPS as u32, gg, 0);
    let gr = module.declare_data_in_data(ids.resume, &mut mdesc);
    mdesc.write_data_addr(MOD_RESUME as u32, gr, 0);
    let ge = module.declare_func_in_data(enter, &mut mdesc);
    mdesc.write_function_addr(MOD_ENTER as u32, ge);
    module.define_data(module_data, &mdesc).map_err(batch("the descriptor"))?;

    // Review F1: AOT 2's `kajo_native_ref`. An app finds a module
    // linked into it by this section of its main image
    // (`NativeModule.linkedInMainImage`), and the symbol marked used
    // (N_NO_DEAD_STRIP on Mach-O) keeps the pointer, and through it the
    // descriptor and every function it names, under `-dead_strip`.
    let apple = format!("{}", module.isa().triple()).contains("apple");
    let ref_data = module.declare_data("kajo_native_ref", Linkage::Local, false, false).map_err(batch("declaring kajo_native_ref"))?;
    let mut rdesc = DataDescription::new();
    rdesc.define(vec![0u8; 8].into_boxed_slice());
    rdesc.set_align(8);
    rdesc.set_used(true);
    if apple { rdesc.set_custom_section("__DATA_CONST,__kajo_native"); }
    let rm = module.declare_data_in_data(module_data, &mut rdesc);
    rdesc.write_data_addr(0, rm, 0);
    module.define_data(ref_data, &rdesc).map_err(batch("kajo_native_ref"))?;

    let stores = STORES.with(|s| std::mem::take(&mut *s.borrow_mut()));
    Ok(Lowered { module_data, methods: total - declined, groups: kept.len(), declined, resume_points: resume_count, functions,
                 reasons, stores })
}


// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md): the second front, code into
// memory of the process.
pub mod memory;

// Calling C from apps, part 3 (docs/modules/ffi-apps.md): the table of C
// functions a Release app may call, as an object file.
pub mod foreign;

// MARK: the object file and the C interface

/// What `kajo_lower_object` reports.
#[repr(C)]
#[derive(Default)]
pub struct KajoLowerReport {
    pub methods: u64,
    pub groups: u64,
    pub declined: u64,
    pub resume_points: u64,
    pub functions: u64,
    pub object_bytes: u64,
    pub read_ms: f64,
    pub lower_ms: f64,
}

/// The facts' text lowered to one object file's bytes for `triple`.
pub fn object(facts: &str, triple: &str, flags: u64) -> Result<(Vec<u8>, KajoLowerReport), String> {
    object_declining(facts, triple, flags).map(|(o, r, _, _)| (o, r))
}

/// `object`, with the reason for each method declined and the store table.
pub fn object_declining(facts: &str, triple: &str, flags: u64) -> Result<(Vec<u8>, KajoLowerReport, Vec<String>, String), String> {
    let t0 = Instant::now();
    let (mut k, methods) = read_facts(facts)?;
    k.flags = flags;
    let t1 = Instant::now();
    let isa = target(triple, flags)?;
    let builder = ObjectBuilder::new(isa, "kajo_native", default_libcall_names()).map_err(|e| e.to_string())?;
    let mut module = ObjectModule::new(builder);
    let l = lower_all(&mut module, k, methods)?;
    let bytes = module.finish().emit().map_err(|e| e.to_string())?;
    let report = KajoLowerReport {
        methods: l.methods as u64, groups: l.groups as u64, declined: l.declined as u64,
        resume_points: l.resume_points as u64, functions: l.functions as u64, object_bytes: bytes.len() as u64,
        read_ms: (t1 - t0).as_secs_f64() * 1e3, lower_ms: t1.elapsed().as_secs_f64() * 1e3,
    };
    Ok((bytes, report, l.reasons, l.stores))
}

/// The interface's version: `kajo_lower_object`'s arguments and
/// `KajoLowerReport`'s shape. The Swift side refuses a library of another.
pub const LOWER_ABI: u32 = 1;

#[no_mangle]
pub extern "C" fn kajo_lower_abi() -> u32 { LOWER_ABI }

pub(crate) fn say(message: *mut u8, capacity: usize, text: &str) {
    if message.is_null() || capacity == 0 { return; }
    let n = text.len().min(capacity - 1);
    unsafe {
        std::ptr::copy_nonoverlapping(text.as_ptr(), message, n);
        *message.add(n) = 0;
    }
}

/// The facts (`len` bytes of UTF-8) lowered for `triple` and written to
/// `out_path`. Answers 0 and fills `report`; 1 when the facts, the target
/// or the file are refused; 2 when the lowering itself failed (a panic,
/// caught here). `message` gets the reason, NUL-terminated.
///
/// # Safety
/// `facts` names `len` readable bytes; `triple` and `out_path` are C
/// strings; `report` is one writable report; `message` names
/// `message_len` writable bytes or is null.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_object(
    facts: *const u8, len: usize, triple: *const std::ffi::c_char, flags: u64, out_path: *const std::ffi::c_char,
    report: *mut KajoLowerReport, message: *mut u8, message_len: usize,
) -> i32 {
    // Review F8: an empty text may come with a null pointer, which
    // `from_raw_parts` does not allow even for no bytes.
    // Part 2c, step 0e (docs/modules/native-tier-compile.md): the whole
    // body inside one catch, as `kajo_lower_memory`'s since part 2b. The
    // lowering answers its faults as results; the catch stays as the net
    // under them (a panic out of an `extern "C"` function aborts).
    let made = std::panic::catch_unwind(|| -> Result<(KajoLowerReport, Vec<String>), String> {
        #[cfg(test)]
        if PANIC_OBJECT_FIRST.with(|p| p.replace(false)) { panic!("the test seam's panic before the strings are read"); }
        let bytes: &[u8] = if facts.is_null() || len == 0 { &[] } else { unsafe { std::slice::from_raw_parts(facts, len) } };
        let triple = unsafe { std::ffi::CStr::from_ptr(triple) }.to_string_lossy().into_owned();
        let path = unsafe { std::ffi::CStr::from_ptr(out_path) }.to_string_lossy().into_owned();
        let text = std::str::from_utf8(bytes).map_err(|_| "the facts are not UTF-8".to_string())?;
        let (object, report, reasons, stores) = object_declining(text, &triple, flags)?;
        std::fs::write(&path, &object).map_err(|e| format!("cannot write {path}: {e}"))?;
        if flags & LOWER_STORE_TABLE != 0 {
            std::fs::write(format!("{path}.stores"), stores.as_bytes()).map_err(|e| format!("cannot write {path}.stores: {e}"))?;
        }
        Ok((report, reasons))
    });
    match made {
        Ok(Ok((r, reasons))) => {
            unsafe { *report = r };
            // On success the message holds the declines, one a line
            // ("name: reason"), as many as fit.
            say(message, message_len, &reasons.join("\n"));
            0
        }
        Ok(Err(why)) => {
            say(message, message_len, &why);
            1
        }
        Err(payload) => {
            say(message, message_len, &format!("the lowering failed: {}", panic_text(&payload)));
            2
        }
    }
}

#[cfg(test)]
thread_local! {
    /// The tests' seam: the next `kajo_lower_object` on this thread panics
    /// at its start.
    static PANIC_OBJECT_FIRST: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    /// Part 2b: each shared function's name and IR as it was defined on
    /// this thread (the tests read whether one holds an ordinary call).
    static SHARED_IR: std::cell::RefCell<Vec<(String, String)>> = const { std::cell::RefCell::new(Vec::new()) };
}

#[cfg(test)]
mod tests {
    use super::*;

    // The lowering itself is tested from Swift, where an image's facts and
    // a VM to run the code are (Tests/KajoVMTests/Native/LoweringTests.swift,
    // the random programs, scripts/native-check.sh). Here: what the reader
    // refuses and how the slow paths' word is packed.

    // Since FACTS_VERSION 2 (decision 92) these four tests wrote the old
    // version into their texts and failed on the version line; the native
    // tier's part 2a writes the version the library reads.
    fn v(rest: &str) -> String { format!("kajo-facts {FACTS_VERSION}\n{rest}") }

    /// Inlined sends, part 1a, step 0: one group record and one descriptor
    /// written by the writer's own functions, read back at the offsets the
    /// fixture `lower/record-offsets.txt` names, which Swift's `ModuleOffset`,
    /// `GroupOffset` and `ResumeOffset` are tested against too
    /// (`NativeLayoutTests.theRecordOffsetsAreTheFixtures`).
    #[test]
    fn the_records_offsets_are_the_fixtures() {
        let text = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/record-offsets.txt")).unwrap_or_default();
        let mut at = std::collections::HashMap::new();
        for l in text.lines().filter(|l| !l.starts_with('#') && !l.trim().is_empty()) {
            let f: Vec<&str> = l.split_whitespace().collect();
            assert_eq!(f.len(), 2, "a fixture line: {l}");
            at.insert(f[0].to_string(), f[1].parse::<usize>().expect("an offset"));
        }
        let o = |n: &str| *at.get(n).unwrap_or_else(|| panic!("the fixture has no {n}"));
        let r64 = |b: &[u8], i: usize| u64::from_le_bytes(b[i..i + 8].try_into().unwrap());
        let mut g = vec![0u8; GROUP_STRIDE];
        put_group_words(&mut g, 0, 11, 12, 13, 14);
        assert_eq!((r64(&g, o("group.h0")), r64(&g, o("group.h1")), r64(&g, o("group.codeLen")), r64(&g, o("group.unit"))), (11, 12, 13, 14));
        assert_eq!((GROUP_ACTIVATE, GROUP_COLD, GROUP_RX, GROUP_DEPTH, GROUP_STRIDE),
                   (o("group.activate"), o("group.cold"), o("group.rx"), o("group.depth"), o("group.stride")));
        let mut m = vec![0u8; MODULE_SIZE];
        put_module_words(&mut m, 21, 22, (23, 24), (25, 26, 27), 28, 29, 30, 31, 32, 33);
        for (n, v) in [("module.magic", 21), ("module.version", 22), ("module.layout0", 23), ("module.layout1", 24),
                       ("module.nilOop", 25), ("module.trueOop", 26), ("module.falseOop", 27), ("module.groupCount", 28),
                       ("module.resumeCount", 29), ("module.generated", 30), ("module.declined", 31),
                       ("module.resumeBase", 32), ("module.unit", 33)] {
            assert_eq!(r64(&m, o(n)), v, "{n}");
        }
        assert_eq!((MOD_GROUPS, MOD_RESUME, MOD_ENTER, MODULE_SIZE), (o("module.groups"), o("module.resume"), o("module.enter"), o("module.size")));
        assert_eq!((RESUME_FN, RESUME_PC, RESUME_DEPTH, RESUME_STRIDE), (o("resume.fn"), o("resume.pc"), o("resume.depth"), o("resume.stride")));
    }

    /// Every layout constant (8, an arbitrary value) and no method.
    pub(crate) fn facts_with_constants() -> String {
        let names = [
            "MAGIC", "FORMAT_VERSION", "LAYOUT_HASH0", "LAYOUT_HASH1", "W_COUNTDOWN", "W_FLAG", "FLAG_BARRIER_WORD",
            "W_SENDS", "W_CACHE", "W_STACKBASE", "W_STACKEND", "W_TABLE", "W_HEAP", "W_NTAB", "W_VT", "W_OUT_FP",
            "W_OUT_HDR", "W_OUT_V", "W_OUT_PC", "W_NSENDS", "W_NRETURNS", "CACHE_ENTRIES", "CACHE_STRIDE", "CACHE_CLS",
            "CACHE_SEL", "CACHE_METHOD", "HDR_CLASS_MASK", "HDR_COUNT_MASK", "HDR_COUNT_SHIFT", "HDR_BYTES_BIT",
            "HDR_READONLY_BIT", "HDR_YOUNG_BIT", "HDR_YOUNG_NURSERY_MASK", "ENTRY_RELOCATING_BIT", "SITE_STORE_IVAR",
            "SITE_STORE_TEMP_VECTOR", "OOP_TAG_MASK", "CLS_SMALLINTEGER", "CLS_SMALLFLOAT", "CLS_CHARACTER",
            "CLS_ARRAY", "CLS_BLOCKCLOSURE", "CLOSURE_METHOD", "CLOSURE_RECEIVER", "CLOSURE_SIZE",
            "W_CLOSURE_ACTIVATIONS", "FRAME_METHOD", "FRAME_CALLER_PC", "FRAME_CALLER_FP", "FRAME_CALLER_HDR",
            "FRAME_CONTEXT", "FRAME_HEADER_WORDS", "EMPTY_CONTEXT", "NILV", "TRUEV", "FALSEV", "OP_ADD", "OP_NOTNIL",
            "OP_VALUE", "W_NFLOATS", "W_RESUME", "W_NCROSS", "ACT_PRIM_FIRST", "ACT_PRIM_LAST", "RESUME_BASE", "UNIT",
            "W_NINLINE", "W_NINLINE_PLAIN", "CLS_BYTEARRAY", "CLS_FLOAT", "CLS_LARGEPOSITIVEINTEGER",
            "CLS_LARGENEGATIVEINTEGER", "HDR_LONG_BYTES_FROM", "W_NFORM_SIZE", "W_NFORM_DIVMOD", "W_NFORM_ATPUT",
            "W_NSPECIAL_SENDS", "CLS_STRING", "CLS_SYMBOL", "CHAR_TAG", "W_NPRIM_BYTEAT", "W_NPRIM_SLOTAT",
            "W_NPRIM_BYTESIZE", "W_NPRIM_BITAND", "W_NPRIM_IDHASH", "W_NPRIM_SCALARAT", "W_NPRIM_SCALARSIZE",
            "W_NEXEC_CLASSOF", "W_OM_SHARED", "SHARED_GC", "GC_CLASS_TABLE", "W_YOUNG", "NA_TOP", "NA_END",
            "NA_FASTLIMIT", "NA_YOUNGMARK", "NA_STASH_BASE", "NA_STASH_NEXT", "NA_STASH_COUNT", "BACKREF_WORDS_SHIFT",
            "HDR_MAX_SLOTS", "CLOSURE_HOME", "GC_CLASS_FORMATS", "GC_CLASS_COUNT", "CLASS_INDEX_SLOT", "FMT_NAMED_MASK",
            "FMT_KIND_SHIFT", "FMT_SEALED_BIT", "FMT_BEHAVIORS_BIT", "W_NALLOC_CLOSURE", "W_NALLOC_BASICNEW",
            "W_NALLOC_BASICNEWN", "METHOD_LITERALS", "METHOD_FLAGS", "MFLAG_NEEDS_HOME",
        ];
        let mut t = format!("kajo-facts {FACTS_VERSION}\n");
        for n in names { t += &format!("const {n} 8\n"); }
        for i in 0..23 { t += &format!("const SPECIAL_SEL_{i} {}\n", 4000 + 16 * i); }
        t
    }

    #[test]
    fn facts_of_another_version_are_refused() {
        let other = FACTS_VERSION + 1;
        assert!(read_facts(&format!("kajo-facts {other}\n")).err().unwrap().contains(&format!("version {other}")));
        assert!(read_facts("const A 1\n").err().unwrap().contains("version line"));
        assert!(read_facts("").err().unwrap().contains("version line"));
    }

    #[test]
    fn a_method_without_its_end_is_refused() {
        let text = v("method 0 0 0 1 0 0 0 4 1 2 0 0 m\nlits\n");
        assert!(read_facts(&text).err().unwrap().contains("truncated"));
    }

    #[test]
    fn a_line_that_does_not_parse_is_refused() {
        assert!(read_facts(&v("ins x\n")).err().unwrap().contains("does not parse"));
        assert!(read_facts(&v("const A\n")).err().unwrap().contains("does not parse"));
        assert!(read_facts(&v("nonsense\n")).err().unwrap().contains("does not parse"));
    }

    #[test]
    fn facts_without_a_layout_constant_are_refused() {
        assert!(read_facts(&v("const MAGIC 1\n")).err().unwrap().contains("no constant"));
    }

    #[test]
    fn the_packed_word_keeps_its_four_fields() {
        let w = wpack(0xab_cdef, 4096, 4095, 0x1fff) as u64;
        assert_eq!(w & 0xff_ffff, 0xab_cdef);
        assert_eq!((w >> 24) & 0x1fff, 4096);
        assert_eq!((w >> 37) & 0x1fff, 4095);
        assert_eq!(w >> 50, 0x1fff);
    }

    /// Review F3: each field at its limit packs; one past it is the
    /// panic `lower_all` never reaches, since a method that could need it
    /// is declined first (`decline_reason`).
    #[test]
    fn the_packed_word_at_each_fields_limit() {
        let (p, d, x) = ((1i64 << 24) - 1, (1i64 << 13) - 1, (1i64 << 14) - 1);
        let w = wpack(p, d, d, x) as u64;
        assert_eq!((w & 0xff_ffff, (w >> 24) & 0x1fff, (w >> 37) & 0x1fff, w >> 50), (p as u64, d as u64, d as u64, x as u64));
        let past = |f: fn() -> i64| std::panic::catch_unwind(f).is_err();
        assert!(past(|| wpack(1 << 24, 0, 0, 0)));
        assert!(past(|| wpack(0, 1 << 13, 0, 0)));
        assert!(past(|| wpack(0, 0, 1 << 13, 0)));
        assert!(past(|| wpack(0, 0, 0, 1 << 14)));
        assert!(past(|| wpack(-1, 0, 0, 0)));
    }

    /// The native tier, compiling in the process, part 2c, step 0c
    /// (docs/modules/native-tier-compile.md): a method whose lowering fails
    /// is declined with its reason and the rest of its batch stands. The
    /// method `bad` pushes nil and falls off its end, which no plan has a
    /// block for (the panic of review F7). On 05d5915 the panic ended the
    /// whole compile.
    /// The unwraps and expects that stay outside the tests (step 0a), each
    /// a fragment of its line and the reason it stays.
    const LOWER_UNWRAPS: &[(&str, &str, &str)] = &[
        ("lib.rs", "self.b.current_block().unwrap()",
         "the builder's own state: a cold block is made only while a block is current (a panic here is the group's, caught)"),
        ("lib.rs", "p.depth_at(e).unwrap()",
         "a planning invariant: a hot entry has a traced depth (`decline_reason`); a panic is the group's, caught"),
        ("memory.rs", "Region::new(DEFAULT_REGION_BYTES, false).unwrap()",
         "a constant inside the bounds `Region::new` checks"),
    ];

    /// Part 2c, step 0e: a panic anywhere inside `kajo_lower_object` (the
    /// tests' seam, before the C strings are read) is the answer 2, not the
    /// process's end. With the seam alone on 05d5915 the seam sat outside
    /// the entry's catch and the test binary aborted.
    #[test]
    fn a_panic_anywhere_inside_the_object_entry_answers_2() {
        PANIC_OBJECT_FIRST.with(|p| p.set(true));
        let t = facts_with_constants();
        let triple = std::ffi::CString::new("aarch64-apple-darwin").unwrap();
        let path = std::ffi::CString::new("/dev/null").unwrap();
        let mut r = KajoLowerReport::default();
        let mut msg = [0u8; 256];
        let rc = unsafe {
            kajo_lower_object(t.as_ptr(), t.len(), triple.as_ptr(), 0, path.as_ptr(), &mut r, msg.as_mut_ptr(), msg.len())
        };
        assert_eq!(rc, 2);
        let m = String::from_utf8_lossy(&msg);
        assert!(m.contains("the test seam's panic"), "{m}");
    }

    /// Inlined sends, part 1b: a caller that sends `sel` (literal 555) to
    /// self, with `callee` (the `inline ... iend` lines) as its guess.
    fn caller_with(callee: &str) -> String {
        let mut t = facts_with_constants();
        t += "method 100 0 0 2 0 0 0 5 1 2 0 0 caller\nlits 555\n";
        t += "ins 0 push_self 0 1 0 0 0 0 0 0\nins 0 send 1 3 0 0 0 1 0 0\nins 0 return_top 4 1 0 0 0 1 0 0\n";
        t += callee;
        t += "end\n";
        t
    }

    /// An eligible callee (a getter: `^x`, its receiver's slot 0) is
    /// inlined at its send and reported by its caller's hash; without the
    /// flag nothing is.
    #[test]
    fn an_eligible_callee_is_inlined_and_reported() {
        let callee = "inline 700 0 0 1 0 0 2 555 0\nilits\niins 0 push_ivar 0 2 0 0 0 0 0 0\niins 0 return_top 2 1 0 0 0 1 0 0\niend\n";
        let t = caller_with(callee);
        let (_, r, reasons, _) = object_declining(&t, "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
        assert_eq!((r.methods, r.groups, r.declined), (1, 1, 0), "{reasons:?}");
        assert!(reasons.contains(&"inline: 1 2 700 1".to_string()), "{reasons:?}");
        let (_, _, plain, _) = object_declining(&t, "aarch64-apple-darwin", 0).expect("lowered");
        assert!(plain.is_empty(), "{plain:?}");
    }

    /// A callee whose only flag is the source map's (what every method the
    /// Smalltalk compiler makes carries) is inlined; on 5075147 it was
    /// "flags" and no compiled kernel getter was inlined.
    #[test]
    fn a_callee_with_a_source_map_is_inlined() {
        let callee = "inline 730 0 0 1 16 0 2 555 0\nilits 9\niins 0 push_ivar 0 2 0 0 0 0 0 0\niins 0 return_top 2 1 0 0 0 1 0 0\niend\n";
        let (_, _, reasons, _) = object_declining(&caller_with(callee), "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
        assert!(reasons.contains(&"inline: 1 2 730 1".to_string()), "{reasons:?}");
        for f in [1, 2, 8, 17] {
            let callee = format!("inline 731 0 0 1 {f} 0 2 555 0\nilits\niins 0 push_ivar 0 2 0 0 0 0 0 0\niins 0 return_top 2 1 0 0 0 1 0 0\niend\n");
            let (_, _, reasons, _) = object_declining(&caller_with(&callee), "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
            assert!(reasons.iter().any(|x| x.ends_with("731 flags")), "flags {f}: {reasons:?}");
        }
    }

    /// The flag's value is the one the VM passes (`nativeLowerInline` in
    /// Sources/KajoVM/Native/NativeCompile.swift; InlineTests names it too).
    #[test]
    fn the_inline_flag_is_the_vms() {
        assert_eq!(LOWER_INLINE, 262144);
    }

    /// Inlined sends, part 2: the flags' values are the VM's
    /// (`nativeLowerSpecialForms` and the rest, NativeCompile.swift).
    #[test]
    fn the_special_flags_are_the_vms() {
        assert_eq!((LOWER_SPECIAL_FORMS, LOWER_SPECIAL_SENDS), (1 << 23, 1 << 24));
        assert_eq!((LOWER_BROKEN_FORM_NO_BOUNDS, LOWER_BROKEN_FORM_NO_READONLY, LOWER_BROKEN_FORM_NO_CHECK,
                    LOWER_BROKEN_FORM_TRUNC_DIV), (1 << 25, 1 << 26, 1 << 27, 1 << 28));
        assert_eq!((LOWER_BROKEN_SEND_WRONG_SELECTOR, LOWER_BROKEN_SEND_WRONG_ARGC, LOWER_BROKEN_SEND_NUMBER),
                   (1 << 29, 1 << 30, 1 << 31));
        assert_eq!(LOWER_BROKEN_FORM_PLAIN_STORE, 1 << 32);
        assert_eq!(LOWER_EXEC_FORMS, 1 << 34);
        assert_eq!((LOWER_PRIM_FORMS, LOWER_BROKEN_PRIM_NO_BOUNDS, LOWER_BROKEN_PRIM_NO_LONG, LOWER_BROKEN_PRIM_NO_BARRIER),
                   (1 << 33, 1 << 35, 1 << 36, 1 << 37));
    }

    /// Inlined sends, part 3, step 3: with `LOWER_EXEC_FORMS` the pc after a
    /// `push_closure` (which the VM runs) is a hot pc: one more function,
    /// `kn_R0_2`, which `k_exec`'s continuation names; a method with a
    /// `class_of` lowers with the flag (its answer is a Swift test's).
    #[test]
    fn the_exec_forms_make_a_hot_pc_and_answer_class_of() {
        let mut t = facts_with_constants();
        t += "const OP_ADD 8\nconst OP_NOTNIL 30\n";
        t += "method 100 0 0 2 0 0 0 4 1 2 0 0 m\nlits 0\n";
        t += "ins 0 push_closure 0 2 0 0 0 0 0 0\nins 0 pop 2 1 0 0 0 1 0 0\nins 0 return_self 3 1 0 0 0 0 0 0\nend\n";
        t += "method 200 0 0 2 0 0 0 3 3 4 0 0 c\nlits\n";
        t += "ins 0 push_self 0 1 0 0 0 0 0 0\nins 0 class_of 1 1 0 0 0 1 0 0\nins 0 return_top 2 1 0 0 0 1 0 0\nend\n";
        let (o0, r0) = object(&t, "aarch64-apple-darwin", 0).expect("lowered");
        let (o1, r1) = object(&t, "aarch64-apple-darwin", LOWER_EXEC_FORMS).expect("lowered");
        assert_eq!((r0.methods, r1.methods, r0.declined, r1.declined), (2, 2, 0, 0));
        assert_eq!(r1.functions, r0.functions + 1, "one hot function more");
        let has = |o: &[u8], s: &str| o.windows(s.len()).any(|w| w == s.as_bytes());
        assert!(!has(&o0, "kn_R0_2") && has(&o1, "kn_R0_2"));
    }

    /// Inlined sends, part 4: a closure of a block that needs no home is
    /// made in the method's code under `LOWER_ALLOC_FORMS` (more code, one
    /// function each way), one whose block the facts' `bhome` line names is
    /// not (the same code as without the flag); primitives 4 and 3 lower
    /// under `LOWER_ALLOC_PRIMS`; and the flags' values are the VM's
    /// (`nativeLowerAlloc*` in Sources/KajoVM/Native/NativeCompile.swift).
    #[test]
    fn the_allocation_forms_lower() {
        assert_eq!([LOWER_ALLOC_FORMS, LOWER_ALLOC_PRIMS, LOWER_BROKEN_ALLOC_NO_NEXT, LOWER_BROKEN_ALLOC_NO_BACKREF,
                    LOWER_BROKEN_ALLOC_NO_END, LOWER_BROKEN_ALLOC_NO_FASTLIMIT, LOWER_BROKEN_ALLOC_NO_YOUNG_MARK,
                    LOWER_BROKEN_ALLOC_STATE_FIRST, LOWER_BROKEN_ALLOC_NO_VALUE_TEST, LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE],
                   [1u64 << 38, 1 << 39, 1 << 40, 1 << 41, 1 << 42, 1 << 43, 1 << 44, 1 << 45, 1 << 46, 1 << 47]);
        let closure = |home: &str| {
            let mut t = facts_with_constants();
            t += "const OP_ADD 8\nconst OP_NOTNIL 30\n";
            t += "const CLOSURE_METHOD 0\nconst CLOSURE_RECEIVER 1\nconst CLOSURE_HOME 2\nconst CLOSURE_SIZE 3\n";
            t += &format!("method 100 0 0 2 0 0 0 4 1 2 0 0 m\nlits 0\nbhome{home}\n");
            t += "ins 0 push_closure 0 2 0 0 0 0 0 0\nins 0 pop 2 1 0 0 0 1 0 0\nins 0 return_self 3 1 0 0 0 0 0 0\nend\n";
            t
        };
        let size = |t: &str, f: u64| object(t, "aarch64-apple-darwin", f).expect("lowered").0.len();
        let (off, on, home) = (size(&closure(""), 0), size(&closure(""), LOWER_ALLOC_FORMS), size(&closure(" 0"), LOWER_ALLOC_FORMS));
        assert!(on > off && home == off, "{off} {on} {home}");
        let mut t = facts_with_constants();
        t += "method 300 1 0 2 0 3 0 2 5 6 0 0 n\nlits\nbhome\nins 0 push_nil 0 1 0 0 0 0 0 0\nins 0 return_top 1 1 0 0 0 1 0 0\nend\n";
        t += "method 400 0 0 2 0 4 0 2 7 8 0 0 n0\nlits\nbhome\nins 0 push_nil 0 1 0 0 0 0 0 0\nins 0 return_top 1 1 0 0 0 1 0 0\nend\n";
        let (p0, p1) = (size(&t, 0), size(&t, LOWER_ALLOC_PRIMS));
        assert!(p1 > p0, "{p0} {p1}");
    }

    /// Inlined sends, part 2, step 2: a special send (`=`, index 7) on a
    /// receiver the VM's fast path does not take is made here, and with
    /// inlining a guessed callee of the special selector (a `==` body) is
    /// inlined at it and reported; without `LOWER_SPECIAL_SENDS` nothing is.
    #[test]
    fn a_special_site_takes_an_eligible_callee() {
        let mut t = facts_with_constants();
        t += "const OP_ADD 8\nconst OP_NOTNIL 30\n";
        t += "method 100 1 0 2 0 0 0 5 1 2 0 0 eq\nlits\n";
        t += "ins 0 push_self 0 1 0 0 0 0 0 0\nins 0 push_temp 1 2 0 0 0 1 0 0\nins 15 eq 3 1 0 0 0 2 0 1\n";
        t += "ins 0 return_top 4 1 0 0 0 1 0 0\n";
        t += "inline 760 1 0 2 0 0 4 4112 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 push_temp 1 2 0 0 0 1 0 0\n";
        t += "iins 16 identical 3 1 0 0 0 2 0 1\niins 0 return_top 4 1 0 0 0 1 0 0\niend\nend\n";
        let flags = LOWER_INLINE | LOWER_SPECIAL_SENDS;
        let (_, r, reasons, _) = object_declining(&t, "aarch64-apple-darwin", flags).expect("lowered");
        assert_eq!((r.methods, r.declined), (1, 0), "{reasons:?}");
        assert!(reasons.contains(&"inline: 1 2 760 1".to_string()), "{reasons:?}");
        let (_, _, none, _) = object_declining(&t, "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
        assert!(!none.iter().any(|x| x.starts_with("inline: ")), "{none:?}");
        for b in [LOWER_BROKEN_SEND_WRONG_SELECTOR, LOWER_BROKEN_SEND_WRONG_ARGC, LOWER_BROKEN_SEND_NUMBER] {
            let (_, r, _, _) = object_declining(&t, "aarch64-apple-darwin", LOWER_SPECIAL_SENDS | b).expect("lowered broken");
            assert_eq!((r.methods, r.declined), (1, 0));
        }
    }

    /// Part 2b: under `LOWER_SPECIAL_SENDS` a special site with no inlined
    /// callee is one tail call of the shared `k_special_send`, which holds
    /// no ordinary call (its IR has `return_call`s only) and is defined
    /// only with the flag (so `kajo aot`'s objects keep their bytes). Each
    /// broken variant lowers. (A site with an inlined callee keeps the send
    /// in the method: `a_special_site_takes_an_eligible_callee`.)
    #[test]
    fn a_special_site_is_one_tail_call_of_the_shared_send() {
        let mut t = facts_with_constants();
        t += "const OP_ADD 8\nconst OP_NOTNIL 30\n";
        t += "method 100 1 0 2 0 0 0 5 1 2 0 0 eq\nlits\n";
        t += "ins 0 push_self 0 1 0 0 0 0 0 0\nins 0 push_temp 1 2 0 0 0 1 0 0\nins 15 eq 3 1 0 0 0 2 0 1\n";
        t += "ins 0 return_top 4 1 0 0 0 1 0 0\nend\n";
        let shared = |flags: u64| -> Vec<(String, String)> {
            SHARED_IR.with(|s| s.borrow_mut().clear());
            let (_, r) = object(&t, "aarch64-apple-darwin", flags).expect("lowered");
            assert_eq!((r.methods, r.declined), (1, 0));
            SHARED_IR.with(|s| std::mem::take(&mut *s.borrow_mut()))
        };
        let on = shared(LOWER_SPECIAL_SENDS);
        let off = shared(0);
        let ss = on.iter().find(|(n, _)| n == "k_special_send").expect("k_special_send defined with the flag");
        assert!(!off.iter().any(|(n, _)| n == "k_special_send"), "k_special_send defined without the flag");
        let ordinary = |ir: &str| ir.lines().any(|l| (l.contains(" call ") || l.contains(" call_indirect ")) && !l.contains("return_call"));
        assert!(!ordinary(&ss.1), "k_special_send holds an ordinary call:\n{}", ss.1);
        assert!(ss.1.contains("return_call"), "{}", ss.1);
        let (o1, _) = object(&t, "aarch64-apple-darwin", LOWER_SPECIAL_SENDS).expect("lowered");
        let (o0, _) = object(&t, "aarch64-apple-darwin", 0).expect("lowered");
        assert!(o1.len() > o0.len(), "the shared function's own code");
        for b in [LOWER_BROKEN_SEND_WRONG_SELECTOR, LOWER_BROKEN_SEND_WRONG_ARGC, LOWER_BROKEN_SEND_NUMBER] {
            let ir = shared(LOWER_SPECIAL_SENDS | b);
            assert!(ir.iter().any(|(n, _)| n == "k_special_send"));
        }
    }

    /// A method of the four forms' special sends (`size`, `//`, `\\`,
    /// `at:put:`) lowers with the forms' flag and without it, each of the
    /// broken variants too, and its code is larger with the forms.
    #[test]
    fn the_special_forms_lower() {
        let mut t = facts_with_constants();
        t += "method 100 1 0 4 0 0 0 15 1 2 0 0 forms\nlits\n";
        t += "ins 0 push_temp 0 2 0 0 0 0 0 0\nins 8 size 2 1 0 0 0 1 0 0\nins 0 push_int 3 2 7 0 0 1 0 0\n";
        t += "ins 8 int_div 5 1 0 0 0 2 0 1\nins 0 push_int 6 2 3 0 0 1 0 0\nins 8 mod 8 1 0 0 0 2 0 1\n";
        t += "ins 0 push_temp 9 2 0 0 0 1 0 0\nins 0 push_int 11 2 5 0 0 2 0 0\nins 8 at_put 13 1 0 0 0 3 0 2\n";
        t += "ins 0 return_top 14 1 0 0 0 1 0 0\nend\n";
        let (o0, r0) = object(&t, "aarch64-apple-darwin", 0).expect("lowered without the forms");
        let (o1, r1) = object(&t, "aarch64-apple-darwin", LOWER_SPECIAL_FORMS).expect("lowered with the forms");
        assert_eq!((r0.methods, r0.declined, r1.methods, r1.declined), (1, 0, 1, 0));
        let (plain, forms) = (o0.len(), o1.len());
        assert!(forms > plain, "{forms} against {plain}");
        for b in [LOWER_BROKEN_FORM_NO_BOUNDS, LOWER_BROKEN_FORM_NO_READONLY, LOWER_BROKEN_FORM_NO_CHECK, LOWER_BROKEN_FORM_TRUNC_DIV] {
            let (_, r) = object(&t, "aarch64-apple-darwin", LOWER_SPECIAL_FORMS | b).expect("lowered broken");
            assert_eq!(r.methods, 1);
            assert_eq!((r.methods, r.declined), (1, 0));
        }
    }

    /// Each kind of ineligible callee: its reason, and no site inlined.
    #[test]
    fn each_kind_of_ineligible_callee_has_its_reason() {
        let ret = "iins 0 return_top 1 1 0 0 0 1 0 0\n";
        let cases: Vec<(String, &str)> = vec![
            (format!("inline 701 0 0 1 0 5 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "primitive"),
            (format!("inline 702 0 0 1 0 0 2 555 1\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "block"),
            (format!("inline 703 0 0 1 4 0 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "flags"),
            (format!("inline 704 3 0 1 0 0 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "arguments"),
            (format!("inline 705 0 1 1 0 0 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "temps"),
            (format!("inline 706 0 0 1 0 0 17 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\n{ret}iend\n"), "size"),
            ("inline 707 0 0 1 0 0 4 555 0\nilits 9\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 send 1 3 0 0 0 1 0 0\niend\n".into(), "send"),
            ("inline 708 0 0 1 0 0 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 size 1 1 0 0 0 1 0 1\niend\n".into(), "special send"),
            ("inline 709 0 0 1 0 0 3 555 0\nilits 9\niins 0 push_closure 0 3 0 0 0 0 0 0\niend\n".into(), "closure"),
            ("inline 710 0 0 1 0 0 1 555 0\nilits\niins 0 push_this_context 0 1 0 0 0 0 0 0\niend\n".into(), "thisContext"),
            ("inline 711 0 0 1 0 0 4 555 0\nilits 9\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 send_super 1 3 0 0 0 1 0 0\niend\n".into(), "super"),
            ("inline 712 0 0 1 0 0 2 555 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 nonlocal_return 1 1 0 0 0 1 0 0\niend\n".into(), "non-local return"),
            ("inline 713 0 0 1 0 0 2 555 0\nilits\niins 0 jump 0 2 -2 0 0 0 1 0\niend\n".into(), "backward jump"),
            ("inline 714 0 0 1 0 0 3 555 0\nilits\niins 0 push_self 0 3 0 0 1 0 0 0\niend\n".into(), "ext"),
            ("inline 715 0 0 1 0 0 2 555 0\nilits\niins 0 push_temp 0 2 0 0 0 0 0 0\niend\n".into(), "temps"),
        ];
        for (callee, why) in cases {
            let (_, methods) = read_facts(&caller_with(&callee)).expect("the facts parse");
            let c = &methods[0].inl[0];
            assert_eq!(inline_reason(c), Some(why), "{callee}");
            let (_, _, reasons, _) = object_declining(&caller_with(&callee), "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
            assert!(reasons.iter().any(|r| r.starts_with("inline-no: 1 2 ") && r.ends_with(&why.replace(' ', "_"))), "{why}: {reasons:?}");
            assert!(!reasons.iter().any(|r| r.starts_with("inline: ")), "{why}: {reasons:?}");
        }
    }

    /// A callee guessed for another selector or another argument count is
    /// not inlined (no plain send of its selector).
    #[test]
    fn a_callee_of_another_selector_is_not_inlined() {
        let callee = "inline 720 0 0 1 0 0 2 556 0\nilits\niins 0 push_self 0 1 0 0 0 0 0 0\niins 0 return_top 1 1 0 0 0 1 0 0\niend\n";
        let (_, _, reasons, _) = object_declining(&caller_with(callee), "aarch64-apple-darwin", LOWER_INLINE).expect("lowered");
        assert!(reasons.contains(&"inline-no: 1 2 720 no_plain_send_of_its_selector".to_string()), "{reasons:?}");
    }

    /// A callee line outside a method, and a method that ends inside one,
    /// are refused.
    #[test]
    fn a_callee_outside_its_method_is_refused() {
        assert!(read_facts(&v("inline 700 0 0 1 0 0 2 555 0\n")).is_err());
        let t = v("method 100 0 0 2 0 0 0 1 1 2 0 0 m\nlits\ninline 700 0 0 1 0 0 2 555 0\nend\n");
        assert!(read_facts(&t).err().unwrap().contains("inside a callee"));
    }

    #[test]
    fn a_method_that_fails_to_lower_is_declined_and_the_batch_stands() {
        let mut t = facts_with_constants();
        t += "method 100 0 0 1 0 0 0 1 1 2 0 0 good\nlits\nins 0 return_self 0 1 0 0 0 0 0 0\nend\n";
        t += "method 200 0 0 1 0 0 0 1 3 4 0 0 bad\nlits\nins 0 push_nil 0 1 0 0 0 0 0 0\nend\n";
        let (bytes, r, reasons, _) = object_declining(&t, "aarch64-apple-darwin", 0).expect("the batch stands");
        assert!(!bytes.is_empty());
        assert_eq!((r.methods, r.groups, r.declined), (1, 1, 1), "{reasons:?}");
        assert_eq!(reasons.len(), 1, "{reasons:?}");
        assert!(reasons[0].starts_with("bad: the lowering failed:") && reasons[0].contains("falls through"), "{reasons:?}");
    }

    /// Part 2c, step 0a: no `unwrap` or `expect` is left on a result of
    /// Cranelift, of the memory provider or of the facts outside the
    /// tests; the ones that stay are this table's, each with its reason
    /// (`LOWER_UNWRAPS`), and a table row the sources lack fails as a new
    /// unwrap does.
    #[test]
    fn the_unwraps_left_are_the_tables() {
        let mut found: Vec<String> = vec![];
        for (file, text) in [("lib.rs", include_str!("lib.rs")), ("memory.rs", include_str!("memory.rs"))] {
            let code = text.split("#[cfg(test)]\nmod tests").next().unwrap_or(text);
            for line in code.lines() {
                let l = line.trim();
                if l.starts_with("//") { continue; }
                for pat in [".unwrap()", ".expect(", ".unwrap_or_else(|| panic"] {
                    if l.contains(pat) { found.push(format!("{file}: {l}")); }
                }
            }
        }
        let mut problems = vec![];
        for f in &found {
            if !LOWER_UNWRAPS.iter().any(|(file, frag, _)| f.starts_with(file) && f.contains(frag)) {
                problems.push(format!("an unwrap with no row: {f}"));
            }
        }
        for (file, frag, _) in LOWER_UNWRAPS {
            if !found.iter().any(|f| f.starts_with(file) && f.contains(frag)) {
                problems.push(format!("a row the sources lack: {file} {frag}"));
            }
        }
        println!("lower-unwraps found={} rows={} problems={}", found.len(), LOWER_UNWRAPS.len(), problems.len());
        assert!(problems.is_empty(), "{}", problems.join("\n"));
    }

    #[test]
    fn a_target_that_is_not_arm64_is_refused() {
        assert!(target("x86_64-apple-darwin", 0).err().unwrap().contains("arm64"));
        assert!(target("aarch64-apple-darwin", LOWER_VERIFY).is_ok());
        assert!(target("arm64-apple-ios18.0", 0).is_ok());
    }
}
