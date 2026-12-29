#!/usr/bin/env python3
import hashlib
import os
import shutil
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
ROOT_INSTALLER = REPO_ROOT / "install.sh"

FAKE_CURL = r'''#!/usr/bin/env bash
set -euo pipefail
out=""
url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output)
      out="$2"
      shift 2
      ;;
    --connect-timeout|--max-time|--retry|--retry-delay)
      shift 2
      ;;
    *)
      url="$1"
      shift
      ;;
  esac
done
[[ -n "$out" && -n "$url" ]] || exit 2
if [[ "$url" == *.sha256sum ]]; then
  if command -v sha256sum >/dev/null 2>&1; then
    digest="$(sha256sum "${TIKO_TEST_DART_ZIP}" | awk '{print $1}')"
  else
    digest="$(shasum -a 256 "${TIKO_TEST_DART_ZIP}" | awk '{print $1}')"
  fi
  if [[ "${TIKO_TEST_BAD_DART_CHECKSUM:-0}" == "1" ]]; then
    digest="0000000000000000000000000000000000000000000000000000000000000000"
  fi
  printf '%s  dartsdk.zip\n' "$digest" > "$out"
else
  cp "${TIKO_TEST_DART_ZIP}" "$out"
fi
'''

FAKE_DART = r'''#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo 'Dart SDK version: 3.13.4' >&2
  exit 0
fi
out=""
while [[ $# -gt 0 ]]; do
  if [[ "$1" == "-o" ]]; then
    out="$2"
    shift 2
  else
    shift
  fi
done
if [[ -n "$out" ]]; then
  mkdir -p "$(dirname "$out")"
  cp "${TIKO_TEST_FAKE_BINARY}" "$out"
  chmod +x "$out"
fi
exit 0
'''

FAKE_BINARY = r'''#!/usr/bin/env bash
if [[ "${1:-}" == "--help" && "${TIKO_TEST_FAIL_INSTALLED:-0}" == "1" && "$0" == */bin/tiko ]]; then
  exit 1
fi
if [[ "${1:-}" == "version" ]]; then
  echo 'tiko test'
fi
echo ok
'''

FAKE_SMOKE = r'''#!/usr/bin/env bash
printf '%s|%s\n' "${AGENTD_BIN:-}" "${TIKO_BIN:-}" >> "${TIKO_TEST_SMOKE_LOG}"
exit 0
'''

FAKE_DOCKER = r'''#!/usr/bin/env bash
exit 1
'''

FAKE_PYTHON = r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "${TIKO_TEST_VERIFY_DEPS_LOG}"
exit "${TIKO_TEST_VERIFY_DEPS_RC:-0}"
'''


def write_executable(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)


class RootInstallerTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.repo = self.root / "repo"
        (self.repo / "scripts").mkdir(parents=True)
        (self.repo / "config").mkdir()
        shutil.copy(ROOT_INSTALLER, self.repo / "install.sh")
        shutil.copy(
            REPO_ROOT / "config" / "dart-sdk-sha256",
            self.repo / "config" / "dart-sdk-sha256",
        )
        write_executable(self.repo / "scripts" / "smoke_agentd.sh", FAKE_SMOKE)
        self.home = self.root / "home"
        self.home.mkdir()
        self.bashrc = self.home / ".bashrc"
        self.zshrc = self.home / ".zshrc"
        self.profile = self.home / ".profile"
        self.bashrc.write_text("baseline-bash\n", encoding="utf-8")
        self.zshrc.write_text("baseline-zsh\n", encoding="utf-8")
        self.profile.write_text("baseline-profile\n", encoding="utf-8")
        self.fake_bin = self.root / "fake-bin"
        self.fake_bin.mkdir()
        write_executable(self.fake_bin / "curl", FAKE_CURL)
        write_executable(self.fake_bin / "docker", FAKE_DOCKER)
        write_executable(self.fake_bin / "python3", FAKE_PYTHON)
        self.verify_deps_log = self.root / "verify-deps.log"
        self.fake_binary = self.root / "fake-binary"
        write_executable(self.fake_binary, FAKE_BINARY)
        self.dart_zip = self.root / "dartsdk.zip"
        with zipfile.ZipFile(self.dart_zip, "w") as archive:
            info = zipfile.ZipInfo("dart-sdk/bin/dart")
            info.create_system = 3
            info.external_attr = 0o100755 << 16
            archive.writestr(info, FAKE_DART)
        pin_file = self.repo / "config" / "dart-sdk-sha256"
        fake_digest = hashlib.sha256(self.dart_zip.read_bytes()).hexdigest()
        pin_file.write_text(
            "\n".join(
                f"linux-x64 {fake_digest}" if line.startswith("linux-x64 ") else line
                for line in pin_file.read_text(encoding="utf-8").splitlines()
            )
            + "\n",
            encoding="utf-8",
        )
        self.prefix = self.home / ".local" / "bin"
        self.smoke_log = self.root / "smoke.log"
        self.env = os.environ.copy()
        self.env.pop("PREFIX", None)
        self.env.update(
            {
                "PATH": os.pathsep.join(
                    [
                        str(self.fake_bin),
                        str(self.prefix),
                        "/usr/local/bin",
                        "/usr/bin",
                        "/bin",
                    ]
                ),
                "HOME": str(self.home),
                "TIKO_TEST_DART_ZIP": str(self.dart_zip),
                "TIKO_TEST_FAKE_BINARY": str(self.fake_binary),
                "TIKO_TEST_SMOKE_LOG": str(self.smoke_log),
                "TIKO_TEST_VERIFY_DEPS_LOG": str(self.verify_deps_log),
                "TIKO_TEST_VERIFY_DEPS_RC": "0",
            }
        )

    def tearDown(self):
        self.temp.cleanup()

    def run_installer(
        self, no_path=True, fail_installed=False, verify_deps_rc=0, bad_dart_checksum=False
    ):
        env = self.env.copy()
        env["TIKO_TEST_FAIL_INSTALLED"] = "1" if fail_installed else "0"
        env["TIKO_TEST_VERIFY_DEPS_RC"] = str(verify_deps_rc)
        env["TIKO_TEST_BAD_DART_CHECKSUM"] = "1" if bad_dart_checksum else "0"
        command = [
            "bash",
            str(self.repo / "install.sh"),
            "--non-interactive",
            "--prefix",
            str(self.prefix),
        ]
        if no_path:
            command.append("--no-path")
        return subprocess.run(
            command,
            env=env,
            text=True,
            capture_output=True,
            timeout=60,
        )

    def test_no_path_preserves_shell_rc_and_runs_daemon_smoke(self):
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.bashrc.read_text(encoding="utf-8"), "baseline-bash\n")
        self.assertEqual(self.zshrc.read_text(encoding="utf-8"), "baseline-zsh\n")
        self.assertEqual(self.profile.read_text(encoding="utf-8"), "baseline-profile\n")
        self.assertTrue((self.prefix / "tiko").is_file())
        self.assertTrue((self.prefix / "agentd").is_file())
        smoke = self.smoke_log.read_text(encoding="utf-8")
        self.assertEqual(len(smoke.splitlines()), 1)
        self.assertIn(".install.", smoke)

    def test_default_dart_install_updates_shell_rc(self):
        result = self.run_installer(no_path=False)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(".tiko/dart-sdk/bin", self.bashrc.read_text(encoding="utf-8"))
        self.assertIn(".tiko/dart-sdk/bin", self.zshrc.read_text(encoding="utf-8"))
        self.assertEqual(self.profile.read_text(encoding="utf-8"), "baseline-profile\n")

    def test_failed_installed_smoke_restores_previous_binaries(self):
        self.prefix.mkdir(parents=True)
        (self.prefix / "tiko").write_text("old-tiko", encoding="utf-8")
        (self.prefix / "agentd").write_text("old-agentd", encoding="utf-8")
        result = self.run_installer(fail_installed=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.prefix / "tiko").read_text(encoding="utf-8"), "old-tiko")
        self.assertEqual((self.prefix / "agentd").read_text(encoding="utf-8"), "old-agentd")

    def test_supply_chain_failure_stops_before_install(self):
        result = self.run_installer(verify_deps_rc=1)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.prefix / "tiko").exists())
        self.assertIn("--strict", self.verify_deps_log.read_text(encoding="utf-8"))

    def test_dart_checksum_mismatch_stops_install(self):
        result = self.run_installer(bad_dart_checksum=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.prefix / "tiko").exists())
        self.assertIn("tidak cocok dengan pin", result.stderr)

    def test_sdk_pin_file_covers_supported_platforms(self):
        lines = (REPO_ROOT / "config" / "dart-sdk-sha256").read_text(
            encoding="utf-8"
        ).splitlines()
        pins = dict(line.split() for line in lines)
        self.assertEqual(
            set(pins), {"linux-x64", "linux-arm64", "macos-x64", "macos-arm64"}
        )
        for digest in pins.values():
            self.assertRegex(digest, r"^[0-9a-f]{64}$")


if __name__ == "__main__":
    unittest.main()
