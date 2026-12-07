// Experiment (../DESIGN.md): the front that writes an object file, the first
// experiment's shape, from this crate's source.
use std::time::Instant;

use cranelift_module::default_libcall_names;
use cranelift_object::{ObjectBuilder, ObjectModule};
use kajo_cranelift::{lower_all, read_dump, target};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: kajo-cranelift-lower <dump> <out.o> [--opt none|speed|speed_and_size]");
        std::process::exit(2);
    }
    let opt = args.iter().position(|a| a == "--opt").map(|i| args[i + 1].clone()).unwrap_or("speed".into());
    let text = std::fs::read_to_string(&args[1]).expect("dump");
    let t0 = Instant::now();
    let (k, methods) = read_dump(&text);
    let mut module = ObjectModule::new(ObjectBuilder::new(target(&opt, true), "kajo_native", default_libcall_names()).unwrap());
    let l = lower_all(&mut module, k, methods);
    let object = module.finish().emit().unwrap();
    let ms = t0.elapsed().as_secs_f64() * 1e3;
    std::fs::write(&args[2], &object).unwrap();
    println!(
        "lower: opt={} methods={} groups={} declined={} resumePoints={} functions={} objectBytes={} lowerMs={:.2}",
        opt, l.methods, l.groups, l.declined, l.resume_points, l.functions, object.len(), ms
    );
}
