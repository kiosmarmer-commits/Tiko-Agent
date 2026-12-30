#!/usr/bin/env python3
import hashlib
import os
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
INSTALLER = REPO_ROOT / "scripts" / "install.sh"

FAKE_CURL = r'''#!/usr/bin/env python3
import os
import shutil
import sys

args = sys.argv[1:]
out = None
i = 0
while i < len(args):
    if args[i] in ("-o", "--output"):
        out = args[i + 1]
        i += 2
        continue
    if args[i] in ("--connect-timeout", "--max-time", "--retry", "--retry-delay"):
        i += 2
        continue
    i += 1
url = args[-1]
name = url.rsplit("/", 1)[-1]
source = os.path.join(os.environ["TIKO_TEST_FIXTURES"], name)
if out is None or not os.path.isfile(source):
    print("missing fixture: " + name, file=sys.stderr)
    sys.exit(22)
shutil.copyfile(source, out)
'''

FAKE_UNAME = r'''#!/usr/bin/env bash
case "${1:-}" in
  -s) printf '%s\n' "${TIKO_TEST_OS:-Linux}" ;;
  -m) printf '%s\n' "${TIKO_TEST_ARCH:-x86_64}" ;;
  *) exit 1 ;;
esac
'''

FAKE_GH = r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "${TIKO_TEST_GH_LOG}"
exit "${TIKO_TEST_GH_RC:-0}"
'''

NORMAL_BINARY = r'''#!/usr/bin/env bash
echo ok
'''

FAIL_TIKO_BINARY = r'''#!/usr/bin/env bash
if [[ "${1:-}" == "version" ]]; then
  exit 1
fi
echo ok
'''

PLATFORMS = {
    "linux-x64": {
        "os": "Linux",
        "arch": "x86_64",
        "tiko": "tiko-linux-x64",
        "agentd": "agentd-linux-x64",
        "bin_tiko": "tiko",
        "bin_agentd": "agentd",
    },
    "darwin-arm64": {
        "os": "Darwin",
        "arch": "arm64",
        "tiko": "tiko-darwin-arm64",
        "agentd": "agentd-darwin-arm64",
        "bin_tiko": "tiko",
        "bin_agentd": "agentd",
    },
    "windows-x64": {
        "os": "MINGW64_NT-10.0",
        "arch": "x86_64",
        "tiko": "tiko-windows-x64.exe",
        "agentd": "agentd-windows-x64.exe",
        "bin_tiko": "tiko.exe",
        "bin_agentd": "agentd.exe",
    },
}


def write_executable(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)


class ReleaseInstallerTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.fixtures = self.root / "fixtures"
        self.fixtures.mkdir()
        self.fake_bin = self.root / "fake-bin"
        self.fake_bin.mkdir()
        self.home = self.root / "home"
        self.home.mkdir()
        self.prefix = self.root / "prefix"
        write_executable(self.fake_bin / "curl", FAKE_CURL)
        write_executable(self.fake_bin / "uname", FAKE_UNAME)
        write_executable(self.fake_bin / "gh", FAKE_GH)
        self.gh_log = self.root / "gh.log"

    def tearDown(self):
        self.temp.cleanup()

    def make_release(
        self,
        platform="linux-x64",
        omit_agentd_checksum=False,
        corrupt_agentd_checksum=False,
        missing_agentd_binary=False,
        fail_tiko=False,
        similar_tiko_name=False,
    ):
        config = PLATFORMS[platform]
        tiko_name = config["tiko"]
        agentd_name = config["agentd"]
        write_executable(
            self.fixtures / tiko_name,
            FAIL_TIKO_BINARY if fail_tiko else NORMAL_BINARY,
        )
        if not missing_agentd_binary:
            write_executable(self.fixtures / agentd_name, NORMAL_BINARY)
        for name in (tiko_name, agentd_name):
            (self.fixtures / f"{name}.attestation.jsonl").write_text(
                "{}\n", encoding="utf-8"
            )
        entries = []
        for name in (tiko_name, agentd_name):
            if name == agentd_name and omit_agentd_checksum:
                continue
            path = self.fixtures / name
            if not path.exists():
                continue
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if name == agentd_name and corrupt_agentd_checksum:
                digest = "0" * 64
            entry_name = name + ".extra" if similar_tiko_name and name == tiko_name else name
            entries.append(f"{digest}  {entry_name}")
        (self.fixtures / "SHA256SUMS").write_text(
            "\n".join(entries) + "\n", encoding="utf-8"
        )
        return config

    def run_installer(self, config, verify_provenance=False, gh_rc=0):
        env = os.environ.copy()
        env.update(
            {
                "PATH": str(self.fake_bin) + os.pathsep + env["PATH"],
                "HOME": str(self.home),
                "TIKO_TEST_FIXTURES": str(self.fixtures),
                "TIKO_TEST_OS": config["os"],
                "TIKO_TEST_ARCH": config["arch"],
                "TIKO_TEST_GH_LOG": str(self.gh_log),
                "TIKO_TEST_GH_RC": str(gh_rc),
            }
        )
        command = [
            "bash",
            str(INSTALLER),
            "--prefix",
            str(self.prefix),
            "--version",
            "test",
        ]
        if verify_provenance:
            command.append("--verify-provenance")
        return subprocess.run(
            command,
            env=env,
            text=True,
            capture_output=True,
            timeout=45,
        )

    def assert_not_installed(self, config):
        self.assertFalse((self.prefix / "bin" / config["bin_tiko"]).exists())
        self.assertFalse((self.prefix / "bin" / config["bin_agentd"]).exists())

    def test_valid_linux_release_installs_both_binaries(self):
        config = self.make_release()
        result = self.run_installer(config)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue((self.prefix / "bin" / "tiko").is_file())
        self.assertTrue((self.prefix / "bin" / "agentd").is_file())
        self.assertIn("tiko dan agentd", result.stdout)

    def test_valid_darwin_release_installs_both_binaries(self):
        config = self.make_release("darwin-arm64")
        result = self.run_installer(config)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue((self.prefix / "bin" / "tiko").is_file())
        self.assertTrue((self.prefix / "bin" / "agentd").is_file())

    def test_valid_windows_release_uses_exe_names(self):
        config = self.make_release("windows-x64")
        result = self.run_installer(config)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue((self.prefix / "bin" / "tiko.exe").is_file())
        self.assertTrue((self.prefix / "bin" / "agentd.exe").is_file())

    def test_missing_agentd_checksum_is_rejected(self):
        config = self.make_release(omit_agentd_checksum=True)
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("agentd-linux-x64", result.stderr)
        self.assert_not_installed(config)

    def test_mismatched_agentd_checksum_is_rejected(self):
        config = self.make_release(corrupt_agentd_checksum=True)
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assert_not_installed(config)

    def test_similar_filename_does_not_satisfy_exact_checksum(self):
        config = self.make_release(similar_tiko_name=True)
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assert_not_installed(config)

    def test_missing_agentd_binary_is_rejected(self):
        config = self.make_release(missing_agentd_binary=True)
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assert_not_installed(config)

    def test_failed_smoke_test_preserves_existing_binaries(self):
        config = self.make_release(fail_tiko=True)
        bin_dir = self.prefix / "bin"
        bin_dir.mkdir(parents=True)
        (bin_dir / "tiko").write_text("old-tiko", encoding="utf-8")
        (bin_dir / "agentd").write_text("old-agentd", encoding="utf-8")
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((bin_dir / "tiko").read_text(encoding="utf-8"), "old-tiko")
        self.assertEqual((bin_dir / "agentd").read_text(encoding="utf-8"), "old-agentd")

    def test_provenance_verification_runs_for_both_binaries(self):
        config = self.make_release()
        result = self.run_installer(config, verify_provenance=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        log = self.gh_log.read_text(encoding="utf-8")
        self.assertEqual(log.count("attestation verify"), 2)
        self.assertIn("--signer-workflow", log)

    def test_failed_provenance_verification_is_rejected(self):
        config = self.make_release()
        result = self.run_installer(config, verify_provenance=True, gh_rc=1)
        self.assertNotEqual(result.returncode, 0)
        self.assert_not_installed(config)

    def test_missing_provenance_bundle_is_rejected(self):
        config = self.make_release()
        (self.fixtures / f"{config['agentd']}.attestation.jsonl").unlink()
        result = self.run_installer(config, verify_provenance=True)
        self.assertNotEqual(result.returncode, 0)
        self.assert_not_installed(config)

    def test_unsupported_macos_x64_fails_closed(self):
        config = {
            "os": "Darwin",
            "arch": "x86_64",
            "bin_tiko": "tiko",
            "bin_agentd": "agentd",
        }
        result = self.run_installer(config)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("belum memiliki artifact", result.stderr)
        self.assert_not_installed(config)

    def test_web_bundle_installed_when_available_and_verified(self):
        config = self.make_release()
        web_content = "apps/agent_flutter/build/web/index.html"
        zip_path = self.fixtures / "tiko-web-ui.zip"
        with zipfile.ZipFile(zip_path, "w") as zf:
            zf.writestr(web_content, "<html>tiko</html>")
        digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
        with open(self.fixtures / "SHA256SUMS", "a", encoding="utf-8") as f:
            f.write(f"{digest}  tiko-web-ui.zip\n")
        result = self.run_installer(config)
        self.assertEqual(result.returncode, 0, result.stderr)
        extracted = self.prefix / "share" / "tiko-web" / web_content
        self.assertTrue(extracted.exists())
        self.assertIn("WEB_ROOT", result.stdout)

    def test_web_bundle_bad_checksum_skipped_but_binaries_installed(self):
        config = self.make_release()
        zip_path = self.fixtures / "tiko-web-ui.zip"
        with zipfile.ZipFile(zip_path, "w") as zf:
            zf.writestr("apps/agent_flutter/build/web/index.html", "<html>tiko</html>")
        with open(self.fixtures / "SHA256SUMS", "a", encoding="utf-8") as f:
            f.write(f"{'0' * 64}  tiko-web-ui.zip\n")
        result = self.run_installer(config)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.prefix / "bin" / config["bin_tiko"]).exists())
        self.assertTrue((self.prefix / "bin" / config["bin_agentd"]).exists())
        self.assertFalse((self.prefix / "share" / "tiko-web").exists())


if __name__ == "__main__":
    unittest.main()
