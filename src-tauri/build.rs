use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    tauri_build::build();

    let audiocpp_bin_dir = env::var("AUDIOCPP_BIN_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(r"D:\projects\audio.cpp\build-vieneu\bin"));

    println!("cargo:rerun-if-env-changed=AUDIOCPP_BIN_DIR");
    println!("cargo:rerun-if-changed={}", audiocpp_bin_dir.join("audiocpp.lib").display());
    println!("cargo:rerun-if-changed={}", audiocpp_bin_dir.join("audiocpp.dll").display());

    println!("cargo:rustc-link-search=native={}", audiocpp_bin_dir.display());
    println!("cargo:rustc-link-lib=dylib=audiocpp");

    #[cfg(target_os = "windows")]
    {
        let dll_src = audiocpp_bin_dir.join("audiocpp.dll");
        if dll_src.exists() {
            if let Ok(out_dir) = env::var("OUT_DIR") {
                // OUT_DIR is <target>/<profile>/build/<pkg>-<hash>/out -> walk up 3 levels to <target>/<profile>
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
