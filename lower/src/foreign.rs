// Calling C from apps, part 3 (docs/modules/ffi-apps.md): the table of C
// functions a Release app may call, as one object file, written with the
// lowering's own object writer and no C compiler.
//
// The object holds one entry a function in the section
// `__DATA_CONST,__kajo_ffi`: the function's address, which the link binds,
// and the address of its names (the library's file and the function, each
// ended by a 0). An app finds the entries by the section
// (`ForeignLinkTable`, Sources/KajoVM/Foreign/ForeignLinkTable.swift). Each
// entry is marked used, or `-dead_strip` would drop it, and its symbol is
// named by the binding that wants the function (`MyLib class>>open:`): when
// the function does not exist, the linker's error names both.
//
// The libraries and frameworks to link ride in the object as
// LC_LINKER_OPTION load commands. The `object` crate reads that command and
// cannot write it, so it is put into the written bytes.
use cranelift_module::{default_libcall_names, DataDescription, Linkage, Module};
use cranelift_object::{ObjectBuilder, ObjectModule};

/// Leaves the used mark off (the control: the linker then drops the table).
pub const FOREIGN_UNUSED: u64 = 1;

/// The object for `spec`, one item a line, its fields separated by tabs:
/// `link <option>...` a request to the linker, `entry <library's file>
/// <function> <the bindings' names>` a function.
pub fn table(spec: &str, triple: &str, flags: u64) -> Result<Vec<u8>, String> {
    if !triple.contains("apple") { return Err(format!("the table of C functions is written for an Apple app, not {triple}")); }
    let builder = ObjectBuilder::new(crate::target(triple, 0)?, "kajo_ffi", default_libcall_names()).map_err(|e| e.to_string())?;
    let mut m = ObjectModule::new(builder);
    let signature = m.make_signature();
    let used = flags & FOREIGN_UNUSED == 0;
    let mut links: Vec<Vec<&str>> = Vec::new();
    let mut entries = 0;
    for line in spec.lines() {
        let f: Vec<&str> = line.split('\t').collect();
        match f[..] {
            ["link", ..] if f.len() > 1 => links.push(f[1..].to_vec()),
            ["entry", library, function, name] if !function.is_empty() && !name.is_empty() => {
                let fail = |e: cranelift_module::ModuleError| format!("the entry of {function}: {e}");
                let mut text = DataDescription::new();
                text.define([library.as_bytes(), &[0], function.as_bytes(), &[0]].concat().into_boxed_slice());
                let names = m.declare_data(&format!("kajo_foreign_names.{entries}"), Linkage::Local, false, false).map_err(fail)?;
                m.define_data(names, &text).map_err(fail)?;
                let mut d = DataDescription::new();
                d.define(vec![0u8; 16].into_boxed_slice());
                d.set_align(8);
                d.set_used(used);
                d.set_custom_section("__DATA_CONST,__kajo_ffi");
                let target = m.declare_function(function, Linkage::Import, &signature).map_err(fail)?;
                let target = m.declare_func_in_data(target, &mut d);
                d.write_function_addr(0, target);
                let names = m.declare_data_in_data(names, &mut d);
                d.write_data_addr(8, names, 0);
                let entry = m.declare_data(name, Linkage::Local, false, false).map_err(fail)?;
                m.define_data(entry, &d).map_err(fail)?;
                entries += 1;
            }
            _ => return Err(format!("not a line of the table: {line:?}")),
        }
    }
    let bytes = m.finish().emit().map_err(|e| e.to_string())?;
    if links.is_empty() { Ok(bytes) } else { with_link_requests(&bytes, &links) }
}

/// `b` (a little-endian 64-bit Mach-O object) with one LC_LINKER_OPTION for
/// each of `links` after its load commands: every file offset behind them
/// moves by the bytes put in.
fn with_link_requests(b: &[u8], links: &[Vec<&str>]) -> Result<Vec<u8>, String> {
    let word = |at: usize| -> Result<u32, String> {
        let w = b.get(at..at + 4).ok_or("the object ends inside its load commands")?;
        Ok(u32::from_le_bytes([w[0], w[1], w[2], w[3]]))
    };
    if word(0)? != 0xfeed_facf { return Err("the object is not a 64-bit Mach-O file".into()); }
    let mut requests: Vec<u8> = Vec::new();
    for l in links {
        let mut strings: Vec<u8> = l.iter().flat_map(|o| o.bytes().chain([0])).collect();
        while (12 + strings.len()) % 8 != 0 { strings.push(0); }
        for w in [0x2du32, (12 + strings.len()) as u32, l.len() as u32] { requests.extend(w.to_le_bytes()); }
        requests.extend(strings);
    }
    let (count, size) = (word(16)?, word(20)?);
    let end = 32 + size as usize;
    // The sections' alignment in the file is kept.
    let moved = requests.len().next_multiple_of(16);
    let mut out = b.to_vec();
    let mut shift = |at: usize| -> Result<(), String> {
        let v = word(at)?;
        if v != 0 { crate::put32(&mut out, at, v + moved as u32); }
        Ok(())
    };
    let mut at = 32;
    for _ in 0..count {
        match word(at)? {
            0x19 => {
                // LC_SEGMENT_64: its file offset, each section's and its relocations'.
                shift(at + 40)?;
                for s in 0..word(at + 64)? as usize {
                    shift(at + 72 + s * 80 + 48)?;
                    shift(at + 72 + s * 80 + 56)?;
                }
            }
            0x02 => for o in [8, 16] { shift(at + o)?; },                      // LC_SYMTAB
            0x0b => for o in [32, 40, 48, 56, 64, 72] { shift(at + o)?; },     // LC_DYSYMTAB
            0x32 | 0x24 | 0x25 => {}                                           // a build or minimum version
            other => return Err(format!("the object has the load command {other:#x}, whose file offsets are not known")),
        }
        at += word(at + 4)? as usize;
    }
    crate::put32(&mut out, 16, count + links.len() as u32);
    crate::put32(&mut out, 20, size + requests.len() as u32);
    requests.resize(moved, 0);
    out.splice(end..end, requests);
    Ok(out)
}

/// `spec` (`len` bytes of UTF-8, `table`'s lines) written as an object for
/// `triple` to `out_path`. Answers as `kajo_lower_object` does: 0, 1 (a
/// refusal) or 2 (a panic, caught here), `message` with the reason.
///
/// # Safety
/// `spec` names `len` readable bytes or is null with a `len` of 0; `triple`
/// and `out_path` are C strings; `message` names `message_len` writable
/// bytes or is null.
#[no_mangle]
pub unsafe extern "C" fn kajo_lower_foreign_table(
    spec: *const u8, len: usize, triple: *const std::ffi::c_char, flags: u64, out_path: *const std::ffi::c_char,
    message: *mut u8, message_len: usize,
) -> i32 {
    let made = std::panic::catch_unwind(|| -> Result<(), String> {
        let bytes: &[u8] = if spec.is_null() || len == 0 { &[] } else { unsafe { std::slice::from_raw_parts(spec, len) } };
        let triple = unsafe { std::ffi::CStr::from_ptr(triple) }.to_string_lossy().into_owned();
        let path = unsafe { std::ffi::CStr::from_ptr(out_path) }.to_string_lossy().into_owned();
        let text = std::str::from_utf8(bytes).map_err(|_| "the table's text is not UTF-8".to_string())?;
        let object = table(text, &triple, flags)?;
        std::fs::write(&path, object).map_err(|e| format!("cannot write {path}: {e}"))
    });
    match made {
        Ok(Ok(())) => 0,
        Ok(Err(why)) => {
            crate::say(message, message_len, &why);
            1
        }
        Err(payload) => {
            crate::say(message, message_len, &format!("the table's writer failed: {}", crate::panic_text(&payload)));
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SPEC: &str = "link\t-lz\nlink\t-framework\tSecurity\nentry\t\tgetpid\tMine class>>pid\n\
                        entry\tlibz.dylib\tcrc32\tMine class>>crc:, Other class>>crc:\n";
    const MAC: &str = "arm64-apple-macosx15.0";

    /// Each load command's number and bytes.
    fn commands(b: &[u8]) -> Vec<(u32, Vec<u8>)> {
        let g = |at: usize| u32::from_le_bytes(b[at..at + 4].try_into().unwrap());
        let (mut at, mut out) = (32, Vec::new());
        for _ in 0..g(16) {
            let n = g(at + 4) as usize;
            out.push((g(at), b[at..at + n].to_vec()));
            at += n;
        }
        assert_eq!(at, 32 + g(20) as usize, "the commands' sizes add up to the header's");
        out
    }

    /// The linker reads the object in the Swift tests and `new-check`; here
    /// the parts the edit moves.
    #[test]
    fn the_requests_go_in_and_every_offset_moves_with_them() {
        let with = table(SPEC, MAC, 0).unwrap();
        let entries: String = SPEC.lines().filter(|l| l.starts_with("entry")).map(|l| format!("{l}\n")).collect();
        let without = table(&entries, MAC, 0).unwrap();
        let (a, b) = (commands(&without), commands(&with));
        assert_eq!(b.len(), a.len() + 2);
        let text = |c: &(u32, Vec<u8>)| String::from_utf8_lossy(&c.1[12..]).trim_end_matches('\0').to_string();
        assert_eq!((b[a.len()].0, text(&b[a.len()])), (0x2d, "-lz".to_string()));
        assert_eq!((b[a.len() + 1].0, text(&b[a.len() + 1])), (0x2d, "-framework\0Security".to_string()));
        // The symbol table is the same bytes at the moved place.
        let at = |c: &[(u32, Vec<u8>)], o: usize| {
            let t = &c.iter().find(|x| x.0 == 0x02).unwrap().1;
            u32::from_le_bytes(t[o..o + 4].try_into().unwrap()) as usize
        };
        let moved = with.len() - without.len();
        assert_eq!((at(&b, 8), at(&b, 16)), (at(&a, 8) + moved, at(&a, 16) + moved));
        let (from, size) = (at(&a, 16), at(&a, 20));
        assert_eq!(without[from..from + size], with[from + moved..from + moved + size]);
        let strings = String::from_utf8_lossy(&without[from..from + size]).to_string();
        for s in ["_getpid", "_crc32", "_Mine class>>pid", "_Mine class>>crc:, Other class>>crc:"] {
            assert!(strings.contains(&format!("{s}\0")), "{s} in {strings:?}");
        }
    }

    #[test]
    fn what_is_no_table_is_refused_with_its_reason() {
        let no = |spec: &str, triple: &str| table(spec, triple, 0).unwrap_err();
        assert!(no("entry\t\tgetpid\n", MAC).contains("not a line of the table"));
        assert!(no("entry\t\t\tA class>>b\n", MAC).contains("not a line of the table"));
        assert!(no("link\n", MAC).contains("not a line of the table"));
        assert!(no("entry\t\tf\tA class>>b\nentry\t\tg\tA class>>b\n", MAC).contains("the entry of g"));
        assert!(no(SPEC, "aarch64-unknown-linux-gnu").contains("an Apple app"));
        let (triple, path) = (std::ffi::CString::new(MAC).unwrap(), std::ffi::CString::new("/no/such/directory/t.o").unwrap());
        let mut said = [0u8; 128];
        let rc = unsafe {
            kajo_lower_foreign_table(SPEC.as_ptr(), SPEC.len(), triple.as_ptr(), 0, path.as_ptr(), said.as_mut_ptr(), said.len())
        };
        assert!(rc == 1 && String::from_utf8_lossy(&said).contains("cannot write"));
    }

    /// An empty table is an object all the same (a project whose image binds
    /// nothing outside its tests).
    #[test]
    fn no_function_is_an_object_with_no_entry() {
        assert!(!String::from_utf8_lossy(&table("", MAC, 0).unwrap()).contains("__kajo_ffi"));
    }
}
