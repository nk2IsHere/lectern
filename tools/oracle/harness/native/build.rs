// Stamps the DLL with the commit it was built from (or MCSM_HARNESS_BUILD)
// and embeds the per-exe data files (harness/exes/*.json) as EXES, a list of
// (file stem, text). The S2 crate's build.rs includes this file.
use std::path::{Path, PathBuf};

fn exes_dir() -> PathBuf {
    let manifest = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").unwrap());
    manifest
        .ancestors()
        .map(|d| d.join("exes"))
        .find(|d| d.is_dir())
        .expect("tools/oracle/harness/exes")
}

fn embed_exes(out: &Path) {
    let dir = exes_dir();
    println!("cargo:rerun-if-changed={}", dir.display());
    let mut files: Vec<PathBuf> = std::fs::read_dir(&dir)
        .unwrap()
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "json"))
        .collect();
    files.sort();
    let mut src = String::from("pub static EXES: &[(&str, &str)] = &[\n");
    for f in &files {
        println!("cargo:rerun-if-changed={}", f.display());
        let stem = f.file_stem().unwrap().to_string_lossy();
        src.push_str(&format!(
            "    ({stem:?}, include_str!({:?})),\n",
            f.display().to_string()
        ));
    }
    src.push_str("];\n");
    std::fs::write(out.join("exes.rs"), src).unwrap();
}

fn main() {
    println!("cargo:rerun-if-env-changed=MCSM_HARNESS_BUILD");
    println!("cargo:rerun-if-changed=build.rs");
    let v = std::env::var("MCSM_HARNESS_BUILD")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            std::process::Command::new("git")
                .args(["rev-parse", "--short", "HEAD"])
                .output()
                .ok()
                .and_then(|o| String::from_utf8(o.stdout).ok())
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "unknown".into())
        });
    println!("cargo:rustc-env=MCSM_HARNESS_BUILD={v}");
    embed_exes(Path::new(&std::env::var("OUT_DIR").unwrap()));
}
