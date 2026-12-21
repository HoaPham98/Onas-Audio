import contextlib
import io
import json
import plistlib
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_altstore_source as generator


def write_ipa(path: Path, version: str = "0.5.4", build: str = "169552957") -> None:
    info = {
        "CFBundleIdentifier": "com.onas.onasApp",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": build,
    }
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("Payload/Runner.app/Info.plist", plistlib.dumps(info))


def run_generator(tmp_path: Path, version: str, build: str) -> tuple[int, Path]:
    ipa_path = tmp_path / "Onas-Audio-v0.5.4-ios-arm64-unsigned.ipa"
    write_ipa(ipa_path, "0.5.4", "169552957")
    output = tmp_path / "apps.json"
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        code = generator.main(
            [
                "--ipa",
                str(ipa_path),
                "--version",
                version,
                "--tag",
                "v0.5.4",
                "--build-number",
                build,
                "--repository",
                "HoaPham98/Onas-Audio",
                "--output",
                str(output),
            ]
        )
    return code, output


class GenerateAltStoreSourceTests(unittest.TestCase):
    def test_generates_source_from_matching_ipa(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            code, output = run_generator(tmp_path, "0.5.4", "169552957")
            self.assertEqual(code, 0)
            source = json.loads(output.read_text(encoding="utf-8"))
            self.assertEqual(source["name"], "Onas Audio")
            self.assertEqual(source["identifier"], "com.onas.onasApp.source")
            app = source["apps"][0]
            self.assertEqual(app["bundleIdentifier"], "com.onas.onasApp")
            version = app["versions"][0]
            self.assertEqual(version["version"], "0.5.4")
            self.assertEqual(version["buildVersion"], "169552957")
            self.assertEqual(
                version["downloadURL"],
                "https://github.com/HoaPham98/Onas-Audio/releases/download/v0.5.4/"
                "Onas-Audio-v0.5.4-ios-arm64-unsigned.ipa",
            )
            ipa_path = tmp_path / "Onas-Audio-v0.5.4-ios-arm64-unsigned.ipa"
            self.assertEqual(version["size"], ipa_path.stat().st_size)
            self.assertEqual(version["minOSVersion"], "15.0")

    def test_fails_on_version_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            code, output = run_generator(tmp_path, "0.5.5", "169552957")
            self.assertNotEqual(code, 0)
            self.assertFalse(output.exists())

    def test_fails_on_build_number_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            code, output = run_generator(tmp_path, "0.5.4", "12")
            self.assertNotEqual(code, 0)
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
