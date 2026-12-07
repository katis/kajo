// Experiment (docs/modules/cranelift-release.md, part 1): the lowering of
// experiments/cranelift-in-process/jit as an object file for a named target.
use std::time::Instant;

use cranelift_codegen::isa;
use cranelift_codegen::settings::{self, Configurable};
use cranelift_module::default_libcall_names;
use cranelift_object::{ObjectBuilder, ObjectModule};
use kajo_cranelift::{lower_all, read_dump};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: kajo-cranelift-lower-target <dump> <out.o> [--target <triple>] [--opt none|speed|speed_and_size]");
        std::process::exit(2);
    }
    let arg = |name: &str, default: &str| {
        args.iter().position(|a| a == name).map(|i| args[i + 1].clone()).unwrap_or(default.into())
    };
    let (triple, opt) = (arg("--target", "aarch64-apple-darwin"), arg("--opt", "speed"));
    let text = std::fs::read_to_string(&args[1]).expect("dump");
    let t0 = Instant::now();
    let (k, methods) = read_dump(&text);
    let mut fb = settings::builder();
    fb.set("opt_level", &opt).unwrap();
    fb.set("is_pic", "true").unwrap();
    fb.set("preserve_frame_pointers", "false").unwrap();
    let isa = isa::lookup_by_name(&triple).expect("the target").finish(settings::Flags::new(fb)).unwrap();
    let mut module = ObjectModule::new(ObjectBuilder::new(isa, "kajo_native", default_libcall_names()).unwrap());
    let l = lower_all(&mut module, k, methods);
    let object = module.finish().emit().unwrap();
    let ms = t0.elapsed().as_secs_f64() * 1e3;
    std::fs::write(&args[2], &object).unwrap();
    println!(
        "lower: target={} opt={} methods={} groups={} declined={} resumePoints={} functions={} objectBytes={} lowerMs={:.2}",
        triple, opt, l.methods, l.groups, l.declined, l.resume_points, l.functions, object.len(), ms
    );
}
