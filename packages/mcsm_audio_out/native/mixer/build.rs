//! Compiles the vendored decoders (third_party/minimp3, third_party/stb:
//! unmodified, public domain) into the library; Rust calls them through
//! src/decode/codec.rs. The flags match what the package hook's CBuilder
//! used for the C library before (clang -O3), so decoded PCM is unchanged.
//! Each compiler keeps its own default for fused multiply-adds (Apple's
//! clang fuses on arm64, x86-64 builds have none to fuse), so PCM is
//! identical per target, not across them.

fn main() {
    let third = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../third_party");
    println!("cargo:rerun-if-changed={}", third.display());
    // Miri runs no foreign code: the tests that would call the decoders
    // don't run under it.
    if std::env::var_os("CARGO_CFG_MIRI").is_some() {
        return;
    }
    let mut mp3 = cc::Build::new();
    no_contract(&mut mp3);
    // A header: compiled as C, with its implementation switched on.
    let as_c = if mp3.get_compiler().is_like_msvc() { "/TC" } else { "-xc" };
    mp3.file(third.join("minimp3/minimp3_ex.h"))
        .flag(as_c)
        .define("MINIMP3_IMPLEMENTATION", None)
        .define("MINIMP3_FLOAT_OUTPUT", None)
        .opt_level(3)
        .warnings(false)
        .compile("mcsm_minimp3");
    let mut ogg = cc::Build::new();
    no_contract(&mut ogg);
    for f in ["sin", "cos", "exp", "log", "pow"] {
        ogg.define(f, Some(format!("mcsm_vorbis_{f}").as_str()));
    }
    ogg.file(third.join("stb/stb_vorbis.c"))
        .define("STB_VORBIS_NO_PUSHDATA_API", None)
        .define("STB_VORBIS_NO_STDIO", None)
        .opt_level(3)
        .warnings(false)
        .compile("mcsm_stb_vorbis");
}

/// No fused multiply-adds: each multiply and add rounds on its own, as on
/// x86-64 without FMA, so every target computes the same floats.
fn no_contract(b: &mut cc::Build) {
    if b.get_compiler().is_like_msvc() {
        b.flag("/fp:precise");
    } else {
        b.flag("-ffp-contract=off");
    }
}
