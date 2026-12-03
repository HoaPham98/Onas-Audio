use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    let audiocpp_bin_dir = env::var("AUDIOCPP_BIN_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(r"D:\projects\audio.cpp\build-vieneu\bin"));

    println!("cargo:rerun-if-env-changed=AUDIOCPP_BIN_DIR");
    println!(
        "cargo:rerun-if-changed={}",
        audiocpp_bin_dir.join("audiocpp.lib").display()
    );
    println!(
        "cargo:rerun-if-changed={}",
        audiocpp_bin_dir.join("audiocpp.dll").display()
    );

    println!(
        "cargo:rustc-link-search=native={}",
        audiocpp_bin_dir.display()
    );

    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os == "ios" {
        println!("cargo:rustc-link-lib=static=audiocpp");
    } else {
        println!("cargo:rustc-link-lib=dylib=audiocpp");
    }

    if target_os == "windows" {
        let dll_src = audiocpp_bin_dir.join("audiocpp.dll");
        if dll_src.exists() {
            if let Ok(out_dir) = env::var("OUT_DIR") {
                let out_path = PathBuf::from(out_dir);
                if let Some(profile_dir) = out_path.ancestors().nth(3) {
                    let _ = fs::copy(&dll_src, profile_dir.join("audiocpp.dll"));
                    let deps_dir = profile_dir.join("deps");
                    if deps_dir.exists() {
                        let _ = fs::copy(&dll_src, deps_dir.join("audiocpp.dll"));
                    }
                }
            }
        }
    }
}
