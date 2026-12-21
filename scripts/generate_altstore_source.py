#!/usr/bin/env python3
"""Generate an AltSource-compatible apps.json from a packaged Onas iOS IPA."""

from __future__ import annotations

import argparse
import json
import plistlib
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

APP_NAME = "Onas Audio"
SOURCE_IDENTIFIER = "com.onas.onasApp.source"
BUNDLE_IDENTIFIER = "com.onas.onasApp"
DEVELOPER_NAME = "HoaPham98"
MIN_OS_VERSION = "15.0"
ICON_PATH = "assets/brand/logo-icon-512.png"
TINT_COLOR = "#9A4407"
IPA_INFO_PLIST = "Payload/Runner.app/Info.plist"


def read_ipa_info(ipa_path: Path) -> dict:
    try:
        with zipfile.ZipFile(ipa_path) as archive:
            raw = archive.read(IPA_INFO_PLIST)
    except (OSError, zipfile.BadZipFile, KeyError) as exc:
        raise ValueError(f"Unable to read {IPA_INFO_PLIST} from {ipa_path}: {exc}") from exc
    info = plistlib.loads(raw)
    if not isinstance(info, dict):
        raise ValueError(f"{IPA_INFO_PLIST} in {ipa_path} is not a dictionary")
    return info


def validate_ipa(ipa_path: Path, version: str, build_number: str) -> None:
    info = read_ipa_info(ipa_path)
    actual_version = str(info.get("CFBundleShortVersionString", ""))
    actual_build = str(info.get("CFBundleVersion", ""))
    if actual_version != version:
        raise ValueError(
            f"IPA CFBundleShortVersionString {actual_version!r} does not match --version {version!r}"
        )
    if actual_build != build_number:
        raise ValueError(
            f"IPA CFBundleVersion {actual_build!r} does not match --build-number {build_number!r}"
        )


def build_source(
    *,
    ipa_path: Path,
    version: str,
    tag: str,
    build_number: str,
    repository: str,
    release_notes: str | None = None,
) -> dict:
    icon_url = f"https://raw.githubusercontent.com/{repository}/main/{ICON_PATH}"
    release_url = f"https://github.com/{repository}/releases/tag/{tag}"
    download_url = f"https://github.com/{repository}/releases/download/{tag}/{ipa_path.name}"
    notes = (release_notes or "").strip() or (
        f"Bản phát hành {tag}. Xem ghi chú đầy đủ tại {release_url}"
    )
    subtitle = "Đọc EPUB & nghe sách nói tiếng Việt offline"
    return {
        "name": APP_NAME,
        "identifier": SOURCE_IDENTIFIER,
        "subtitle": subtitle,
        "iconURL": icon_url,
        "apps": [
            {
                "name": APP_NAME,
                "bundleIdentifier": BUNDLE_IDENTIFIER,
                "developerName": DEVELOPER_NAME,
                "subtitle": subtitle,
                "localizedDescription": (
                    "Onas Audio kết hợp trình đọc sách EPUB với bộ tổng hợp giọng nói "
                    "tiếng Việt ngoại tuyến (VieNeu TTS), cho phép chuyển đổi liền mạch "
                    "giữa đọc mắt và nghe sách nói mà không phụ thuộc đám mây."
                ),
                "iconURL": icon_url,
                "tintColor": TINT_COLOR,
                "category": "entertainment",
                "appPermissions": {"entitlements": [], "privacy": {}},
                "versions": [
                    {
                        "version": version,
                        "buildVersion": build_number,
                        "date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
                        "localizedDescription": notes,
                        "downloadURL": download_url,
                        "size": ipa_path.stat().st_size,
                        "minOSVersion": MIN_OS_VERSION,
                    }
                ],
            }
        ],
    }


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipa", required=True, type=Path, help="Path to the unsigned iOS IPA.")
    parser.add_argument("--version", required=True, help="Release version without leading 'v'.")
    parser.add_argument("--tag", required=True, help="Git tag, e.g. v0.5.4.")
    parser.add_argument("--build-number", required=True, help="CFBundleVersion for the iOS build.")
    parser.add_argument("--repository", required=True, help="GitHub owner/repo, e.g. HoaPham98/Onas-Audio.")
    parser.add_argument("--output", required=True, type=Path, help="Output path for apps.json.")
    parser.add_argument("--release-notes-file", type=Path, help="Optional file with release notes text.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        validate_ipa(args.ipa, args.version, args.build_number)
        notes = None
        if args.release_notes_file:
            notes = args.release_notes_file.read_text(encoding="utf-8")
        source = build_source(
            ipa_path=args.ipa,
            version=args.version,
            tag=args.tag,
            build_number=args.build_number,
            repository=args.repository,
            release_notes=notes,
        )
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(
            json.dumps(source, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print(f"Wrote AltStore source to {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
