#!/usr/bin/env python3
"""Computes deterministic cross-platform cache hashes for Onas native builds.

Outputs:
  - AUDIOCPP_SHA:       12-char commit SHA of the pinned `third_party/audio.cpp` submodule.
  - AUDIOCPP_CACHE_KEY: 12-char SHA-256 across AUDIOCPP_SHA and
                        `.github/workflows/native-bundle.yml`.
  - NATIVE_HASH:        12-char SHA-256 across AUDIOCPP_SHA,
                        `.github/workflows/native-bundle.yml`, `Cargo.lock`,
                        `crates/onas-core/**` (excluding `target/`), and
                        `apps/onas_app/lib/src/rust/frb_generated.dart`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path


def repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def resolve_audiocpp_sha(root: Path) -> str:
    env_override = os.environ.get("AUDIOCPP_SHA_OVERRIDE", "").strip()
    if env_override:
        return env_override[:12]

    # Prefer the gitlink entry recorded in HEAD / index so Tier 2 CI does not
    # even need to check out `third_party/audio.cpp`.
    for cmd in (
        ["git", "-C", str(root), "rev-parse", "HEAD:third_party/audio.cpp"],
        ["git", "-C", str(root), "ls-tree", "HEAD", "third_party/audio.cpp"],
    ):
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode == 0 and proc.stdout.strip():
            out = proc.stdout.strip()
            if "commit" in out:
                # `160000 commit <sha>\tthird_party/audio.cpp`
                parts = out.split()
                for part in parts:
                    if len(part) >= 12 and all(c in "0123456789abcdef" for c in part.lower()):
                        return part[:12]
            return out[:12]

    # Fallback when submodule is staged in index before commit (`git submodule add`).
    proc = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--stage", "third_party/audio.cpp"],
        capture_output=True,
        text=True,
    )
    if proc.returncode == 0 and proc.stdout.strip():
        parts = proc.stdout.strip().split()
        if len(parts) >= 2:
            return parts[1][:12]

    sub_dir = root / "third_party" / "audio.cpp"
    if sub_dir.exists():
        proc = subprocess.run(
            ["git", "-C", str(sub_dir), "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            return proc.stdout.strip()[:12]

    raise RuntimeError(
        "Unable to resolve third_party/audio.cpp submodule commit SHA."
    )


def normalized_file_bytes(path: Path) -> bytes:
    raw = path.read_bytes()
    # Normalize CRLF -> LF for deterministic cross-OS hashing of text sources.
    return raw.replace(b"\r\n", b"\n")


def collect_native_inputs(root: Path) -> list[Path]:
    inputs: list[Path] = []
    native_bundle_yml = root / ".github" / "workflows" / "native-bundle.yml"
    if native_bundle_yml.is_file():
        inputs.append(native_bundle_yml)

    cargo_lock = root / "Cargo.lock"
    if cargo_lock.is_file():
        inputs.append(cargo_lock)

    frb_dart = root / "apps" / "onas_app" / "lib" / "src" / "rust" / "frb_generated.dart"
    if frb_dart.is_file():
        inputs.append(frb_dart)

    onas_core = root / "crates" / "onas-core"
    for dirpath, dirnames, filenames in os.walk(onas_core):
        dirnames[:] = sorted(d for d in dirnames if d != "target")
        for fname in sorted(filenames):
            fpath = Path(dirpath) / fname
            if fpath.suffix in {".rs", ".toml", ".lock"} or fname == "rust-toolchain.toml":
                inputs.append(fpath)

    return sorted(set(inputs), key=lambda p: p.relative_to(root).as_posix())


def compute_audiocpp_cache_key(root: Path, audiocpp_sha: str) -> str:
    h = hashlib.sha256()
    h.update(f"audiocpp_sha:{audiocpp_sha}\n".encode("utf-8"))
    native_bundle_yml = root / ".github" / "workflows" / "native-bundle.yml"
    if native_bundle_yml.is_file():
        rel = native_bundle_yml.relative_to(root).as_posix()
        h.update(f"file:{rel}\n".encode("utf-8"))
        h.update(normalized_file_bytes(native_bundle_yml))
        h.update(b"\n")
    return h.hexdigest()[:12]


def compute_native_hash(root: Path, audiocpp_sha: str) -> str:
    h = hashlib.sha256()
    h.update(f"audiocpp_sha:{audiocpp_sha}\n".encode("utf-8"))
    for fpath in collect_native_inputs(root):
        rel = fpath.relative_to(root).as_posix()
        h.update(f"file:{rel}\n".encode("utf-8"))
        h.update(normalized_file_bytes(fpath))
        h.update(b"\n")
    return h.hexdigest()[:12]


def main() -> int:
    parser = argparse.ArgumentParser(description="Compute deterministic Onas native cache hashes.")
    parser.add_argument("--json", action="store_true", help="Print JSON output.")
    parser.add_argument(
        "--github-output",
        default="",
        help="Optional path to append AUDIOCPP_SHA, AUDIOCPP_CACHE_KEY, and NATIVE_HASH (e.g. $GITHUB_OUTPUT).",
    )
    args = parser.parse_args()

    root = repo_root()
    audiocpp_sha = resolve_audiocpp_sha(root)
    audiocpp_cache_key = compute_audiocpp_cache_key(root, audiocpp_sha)
    native_hash = compute_native_hash(root, audiocpp_sha)

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8", newline="\n") as fh:
            fh.write(f"AUDIOCPP_SHA={audiocpp_sha}\n")
            fh.write(f"AUDIOCPP_CACHE_KEY={audiocpp_cache_key}\n")
            fh.write(f"NATIVE_HASH={native_hash}\n")

    if args.json:
        print(
            json.dumps(
                {
                    "audiocpp_sha": audiocpp_sha,
                    "audiocpp_cache_key": audiocpp_cache_key,
                    "native_hash": native_hash,
                }
            )
        )
    else:
        print(f"AUDIOCPP_SHA={audiocpp_sha}")
        print(f"AUDIOCPP_CACHE_KEY={audiocpp_cache_key}")
        print(f"NATIVE_HASH={native_hash}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
