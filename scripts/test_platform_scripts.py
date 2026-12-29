#!/usr/bin/env python3
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]

FAKE_PKG = r'''#!/usr/bin/env bash
printf 'pkg %s\n' "$*" >> "${TIKO_TEST_LOG}"
'''

FAKE_DART = r'''#!/usr/bin/env bash
printf 'dart %s\n' "$*" >> "${TIKO_TEST_LOG}"
exit 0
'''

FAKE_FLUTTER = r'''#!/usr/bin/env bash
printf 'flutter %s\n' "$*" >> "${TIKO_TEST_LOG}"
if [[ "${1:-}" == "build" && "${2:-}" == "web" ]]; then
  mkdir -p build/web
  printf '<html>tiko</html>\n' > build/web/index.html
fi
exit 0
'''


def write_executable(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)


class PlatformScriptsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.repo = self.root / "repo"
        (self.repo / "scripts").mkdir(parents=True)
        (self.repo / "apps" / "agent_flutter").mkdir(parents=True)
        for name in ("termux_setup.sh", "run_agentd.sh"):
            shutil.copy(REPO_ROOT / "scripts" / name, self.repo / "scripts" / name)
        self.fake_bin = self.root / "fake-bin"
        self.fake_bin.mkdir()
        write_executable(self.fake_bin / "pkg", FAKE_PKG)
        write_executable(self.fake_bin / "dart", FAKE_DART)
        write_executable(self.fake_bin / "flutter", FAKE_FLUTTER)
        self.log = self.root / "commands.log"
        self.env = os.environ.copy()
        self.env.update(
            {
                "PATH": str(self.fake_bin)
                + os.pathsep
                + "/usr/local/bin:/usr/bin:/bin",
                "HOME": str(self.root),
                "TIKO_TEST_LOG": str(self.log),
            }
        )

    def tearDown(self):
        self.temp.cleanup()

    def run_script(self, name, *args):
        return subprocess.run(
            ["bash", str(self.repo / "scripts" / name), *args],
            cwd=self.repo,
            env=self.env,
            text=True,
            capture_output=True,
            timeout=30,
        )

    def test_termux_default_does_not_build_web(self):
        result = self.run_script("termux_setup.sh")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("CLI/daemon siap", result.stdout)
        self.assertNotIn("flutter", self.log.read_text(encoding="utf-8"))

    def test_termux_with_web_builds_web_ui(self):
        result = self.run_script("termux_setup.sh", "--with-web")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("flutter build web --release", self.log.read_text(encoding="utf-8"))
        self.assertTrue(
            (self.repo / "apps" / "agent_flutter" / "build" / "web" / "index.html").is_file()
        )

    def test_termux_with_web_requires_flutter(self):
        (self.fake_bin / "flutter").unlink()
        result = self.run_script("termux_setup.sh", "--with-web")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Flutter SDK diperlukan", result.stderr)

    def test_run_agentd_warns_without_web_but_still_runs_api(self):
        result = self.run_script("run_agentd.sh")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Peringatan: Web UI belum di-build", result.stderr)
        self.assertIn(
            "dart run apps/agentd/bin/agentd.dart --api",
            self.log.read_text(encoding="utf-8"),
        )

    def test_run_agentd_does_not_warn_when_web_root_exists(self):
        web = self.repo / "apps" / "agent_flutter" / "build" / "web"
        web.mkdir(parents=True)
        (web / "index.html").write_text("<html>tiko</html>", encoding="utf-8")
        result = self.run_script("run_agentd.sh")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("Peringatan: Web UI belum di-build", result.stderr)

    def test_desktop_ci_does_not_embed_agentd_workspace_path(self):
        for name in ("ci.yml", "release.yml"):
            workflow = (REPO_ROOT / ".github" / "workflows" / name).read_text(
                encoding="utf-8"
            )
            self.assertNotIn("--dart-define=AGENTD_BIN", workflow)


if __name__ == "__main__":
    unittest.main()
