#!/usr/bin/env python3
"""Fetch and verify VieNeu-TTS v3 Turbo Q8_0, SEA-G2P dictionary, and Ngoc Huyen (PR #234) voice assets."""

import argparse
import json
import math
import pathlib
import sys
import urllib.request

MODEL_URL = "https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Turbo/resolve/main/gguf/vieneu-v3-turbo-q8_0.gguf"
G2P_DICT_URL = "https://github.com/pnnbao97/sea-g2p/releases/download/v0.11.0/sea_g2p.bin"
PR234_VOICES_JSON_URL = (
    "https://github.com/pnnbao97/VieNeu-TTS/raw/34b1d4495aace58fd5caed6ca36146396129ec2d/"
    "src/vieneu/assets/voices_v3_turbo.json"
)
VOICE_KEY = "Ngọc Huyền"


def download_file(url: str, dest: pathlib.Path, force: bool = False) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists() and dest.stat().st_size > 0 and not force:
        print(f"[skip] {dest} ({dest.stat().st_size:,} bytes)")
        return
    tmp = dest.with_suffix(dest.suffix + ".part")
    print(f"[download] {url} -> {dest}")
    req = urllib.request.Request(url, headers={"User-Agent": "onas-audio-asset-fetcher/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as f:
        total = resp.headers.get("Content-Length")
        total_int = int(total) if total and total.isdigit() else 0
        downloaded = 0
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            f.write(chunk)
            downloaded += len(chunk)
            if total_int > 0:
                pct = (downloaded / total_int) * 100.0
                print(f"\r  {downloaded / (1024 * 1024):.1f} / {total_int / (1024 * 1024):.1f} MB ({pct:.1f}%)", end="")
        if total_int > 0:
            print()
    tmp.replace(dest)


def export_ngoc_huyen_pr234(voice_dir: pathlib.Path, force: bool = False) -> None:
    voice_dir.mkdir(parents=True, exist_ok=True)
    ref_codes_path = voice_dir / "ref_codes.txt"
    speaker_emb_path = voice_dir / "speaker.emb.txt"

    if ref_codes_path.exists() and speaker_emb_path.exists() and not force:
        print(f"[verify] Existing Ngoc Huyen voice files in {voice_dir}")
        verify_ngoc_huyen(ref_codes_path, speaker_emb_path)
        return

    print(f"[fetch] {PR234_VOICES_JSON_URL}")
    req = urllib.request.Request(PR234_VOICES_JSON_URL, headers={"User-Agent": "onas-audio-asset-fetcher/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        data = json.loads(resp.read().decode("utf-8"))

    preset = data["presets"][VOICE_KEY]
    emb = preset["speaker_emb"]
    codes = preset["codes"]

    speaker_emb_path.write_text(",".join(f"{float(v):.8f}" for v in emb) + "\n", encoding="utf-8")
    ref_codes_path.write_text(
        "\n".join(" ".join(str(int(c)) for c in row) for row in codes) + "\n",
        encoding="utf-8",
    )
    verify_ngoc_huyen(ref_codes_path, speaker_emb_path)


def verify_ngoc_huyen(ref_codes_path: pathlib.Path, speaker_emb_path: pathlib.Path) -> None:
    emb_text = speaker_emb_path.read_text(encoding="utf-8").strip()
    emb_vals = [float(x) for x in emb_text.split(",") if x.strip()]
    if len(emb_vals) != 192:
        raise ValueError(f"Expected 192 speaker embedding floats, got {len(emb_vals)}")
    if not all(math.isfinite(x) for x in emb_vals):
        raise ValueError("Speaker embedding contains non-finite values")

    code_lines = [line.strip() for line in ref_codes_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    if not code_lines:
        raise ValueError("ref_codes.txt is empty")
    for idx, line in enumerate(code_lines):
        cols = [int(c) for c in line.split()]
        if len(cols) != 16:
            raise ValueError(f"ref_codes.txt line {idx + 1} has {len(cols)} columns, expected 16")

    print(
        f"[ok] Ngoc Huyen (PR #234): {len(code_lines)}x16 ref_codes, "
        f"192-d speaker_emb (first3={emb_vals[:3]})"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent / "assets" / "vieneu",
        help="Target asset root directory (default: <repo>/assets/vieneu)",
    )
    parser.add_argument("--force", action="store_true", help="Re-download and overwrite existing files")
    args = parser.parse_args()

    model_path = args.root / "models" / "vieneu-v3-turbo-q8_0.gguf"
    g2p_path = args.root / "g2p" / "sea_g2p.bin"
    voice_dir = args.root / "voices" / "ngoc_huyen"

    download_file(MODEL_URL, model_path, force=args.force)
    download_file(G2P_DICT_URL, g2p_path, force=args.force)
    export_ngoc_huyen_pr234(voice_dir, force=args.force)

    for label, p in [("model", model_path), ("g2p", g2p_path)]:
        if not p.exists() or p.stat().st_size == 0:
            raise RuntimeError(f"Missing or empty {label} file: {p}")

    print(f"\nAll assets verified under: {args.root}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
