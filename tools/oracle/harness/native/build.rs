// Stamps the DLL with the commit it was built from (or MCSM_HARNESS_BUILD).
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
}
