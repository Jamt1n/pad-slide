// Adds the icon, manifest and version to the program.
fn main() {
    println!("cargo:rerun-if-changed=padslide.rc");
    println!("cargo:rerun-if-changed=padslide.manifest");
    if std::env::var("CARGO_CFG_WINDOWS").is_err() { return }
    let out = format!("{}/padslide.res.o", std::env::var("OUT_DIR").unwrap());
    let ok = std::process::Command::new("x86_64-w64-mingw32-windres").args(["padslide.rc", "-O", "coff", "-o", &out]).status().expect("brew install mingw-w64").success();
    assert!(ok, "windres failed");
    println!("cargo:rustc-link-arg-bins={out}");
}
