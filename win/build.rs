// Adds the version from ../VERSION, the icon and the manifest to the program.
fn main() {
    for f in ["../VERSION", "padslide.rc", "padslide.manifest"] { println!("cargo:rerun-if-changed={f}"); }
    let version = std::fs::read_to_string("../VERSION").expect("../VERSION").trim().to_string();
    println!("cargo:rustc-env=PADSLIDE_VERSION={version}");
    if std::env::var("CARGO_CFG_WINDOWS").is_err() { return }
    let numbers = version.split('.').chain(["0"; 4]).take(4).collect::<Vec<_>>().join(",");
    let dir = std::env::var("OUT_DIR").unwrap();
    let (rc, out) = (format!("{dir}/padslide.rc"), format!("{dir}/padslide.res.o"));
    std::fs::write(&rc, std::fs::read_to_string("padslide.rc").unwrap().replace("@NUMBERS@", &numbers).replace("@VERSION@", &version)).unwrap();
    let ok = std::process::Command::new("x86_64-w64-mingw32-windres").args([&rc, "-O", "coff", "-o", &out]).status().expect("brew install mingw-w64").success();
    assert!(ok, "windres failed");
    println!("cargo:rustc-link-arg-bins={out}");
}
