use std::env;
use std::fs;
use std::path::{Path, PathBuf};

fn resolve_default_audiocpp_bin_dir(target_os: &str) -> PathBuf {
    let manifest_dir =
        PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap_or_else(|_| ".".to_string()));
    let repo_root = manifest_dir
        .parent()
        .and_then(Path::parent)
        .unwrap_or_else(|| Path::new("."));

    let subdirs: &[&str] = match target_os {
        "windows" => &["build-vieneu-vulkan/bin", "build-vieneu/bin"],
        "android" => &[
            "build-vieneu-android-arm64-vulkan/bin",
            "build-vieneu-android-arm64/bin",
        ],
        "ios" => &[
            "build-vieneu-ios-metal/bin",
            "build-vieneu-ios/bin",
            "build-vieneu/bin",
        ],
        "macos" => &[
            "build-vieneu-macos-metal/bin",
            "build-vieneu-macos/bin",
            "build-vieneu/bin",
        ],
        _ => &[
            "build-vieneu-linux-vulkan/bin",
            "build-vieneu-linux/bin",
            "build-vieneu/bin",
        ],
    };

    let lib_file = match target_os {
        "windows" => "audiocpp.lib",
        "ios" => "libaudiocpp.a",
        "macos" => "libaudiocpp.dylib",
        _ => "libaudiocpp.so",
    };

    let mut roots = vec![repo_root.join("third_party").join("audio.cpp")];
    if let Some(workspace_parent) = repo_root.parent() {
        roots.push(workspace_parent.join("audio.cpp"));
    }

    for root in &roots {
        for sub in subdirs {
            let candidate = root.join(sub);
            if candidate.join(lib_file).exists() {
                return candidate;
            }
        }
    }

    roots[0].join(subdirs[0])
}

fn main() {
    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let audiocpp_bin_dir = env::var("AUDIOCPP_BIN_DIR")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| resolve_default_audiocpp_bin_dir(&target_os));

    println!("cargo:rerun-if-env-changed=AUDIOCPP_BIN_DIR");
    match target_os.as_str() {
        "windows" => {
            println!(
                "cargo:rerun-if-changed={}",
                audiocpp_bin_dir.join("audiocpp.lib").display()
            );
            println!(
                "cargo:rerun-if-changed={}",
                audiocpp_bin_dir.join("audiocpp.dll").display()
            );
        }
        "ios" => {
            println!(
                "cargo:rerun-if-changed={}",
                audiocpp_bin_dir.join("libaudiocpp.a").display()
            );
        }
        "macos" => {
            println!(
                "cargo:rerun-if-changed={}",
                audiocpp_bin_dir.join("libaudiocpp.dylib").display()
            );
        }
        _ => {
            println!(
                "cargo:rerun-if-changed={}",
                audiocpp_bin_dir.join("libaudiocpp.so").display()
            );
        }
    }

    println!(
        "cargo:rustc-link-search=native={}",
        audiocpp_bin_dir.display()
    );

    if target_os == "ios" {
        println!("cargo:rustc-link-lib=static=audiocpp");
        println!("cargo:rustc-link-lib=c++");
        println!("cargo:rustc-link-lib=framework=Metal");
        println!("cargo:rustc-link-lib=framework=Foundation");
        println!("cargo:rustc-link-lib=framework=Accelerate");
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
