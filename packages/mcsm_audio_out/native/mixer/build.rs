//! Compiles the vendored decoders (third_party/minimp3, third_party/stb:
//! unmodified, public domain) into the library; Rust calls them through
//! src/decode/codec.rs. The flags match what the package hook's CBuilder
//! used for the C library before (clang -O3), so decoded PCM is unchanged.

fn main() {
    let third = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../third_party");
    println!("cargo:rerun-if-changed={}", third.display());
    // Miri runs no foreign code: the tests that would call the decoders
    // don't run under it.
    if std::env::var_os("CARGO_CFG_MIRI").is_some() {
        return;
    }
    cc::Build::new()
        .file(third.join("minimp3/minimp3_ex.h"))
        // A header: compiled as C, with its implementation switched on.
        .flag("-xc")
        .define("MINIMP3_IMPLEMENTATION", None)
        .define("MINIMP3_FLOAT_OUTPUT", None)
        .opt_level(3)
        .warnings(false)
        .compile("mcsm_minimp3");
    cc::Build::new()
        .file(third.join("stb/stb_vorbis.c"))
        .define("STB_VORBIS_NO_PUSHDATA_API", None)
        .define("STB_VORBIS_NO_STDIO", None)
        .opt_level(3)
        .warnings(false)
        .compile("mcsm_stb_vorbis");
}
