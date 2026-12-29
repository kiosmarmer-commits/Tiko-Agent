#!/usr/bin/env python3
import hashlib
import tempfile
import unittest
from pathlib import Path

import release_manifest as rm


class ReleaseManifestTest(unittest.TestCase):
    def make_dist(self, root: Path, omit=None):
        dist = root / "dist"
        dist.mkdir()
        omit = omit or set()
        for name in rm.REQUIRED_ARTIFACTS:
            if name not in omit:
                (dist / name).write_bytes(("content:" + name).encode())
        return dist

    def test_validate_accepts_complete_artifact_set(self):
        with tempfile.TemporaryDirectory() as tmp:
            dist = self.make_dist(Path(tmp))
            rm.validate_dist(dist)

    def test_validate_rejects_missing_artifact(self):
        with tempfile.TemporaryDirectory() as tmp:
            dist = self.make_dist(Path(tmp), omit={"agentd-linux-x64"})
            with self.assertRaisesRegex(ValueError, "agentd-linux-x64"):
                rm.validate_dist(dist)

    def test_write_checksums_uses_exact_basenames(self):
        with tempfile.TemporaryDirectory() as tmp:
            dist = self.make_dist(Path(tmp))
            rm.write_checksums(dist)
            lines = (dist / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
            names = [line.split("  ", 1)[1] for line in lines]
            self.assertIn("tiko-linux-x64", names)
            self.assertIn("agentd-windows-x64.exe", names)
            self.assertIn("tiko-agent-android.apk", names)
            self.assertNotIn("SHA256SUMS", names)
            for line in lines:
                digest, name = line.split("  ", 1)
                self.assertEqual(digest, hashlib.sha256((dist / name).read_bytes()).hexdigest())

    def test_rewriting_checksums_does_not_include_previous_checksum_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            dist = self.make_dist(Path(tmp))
            rm.write_checksums(dist)
            rm.write_checksums(dist)
            names = [
                line.split("  ", 1)[1]
                for line in (dist / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
            ]
            self.assertNotIn("SHA256SUMS", names)
            self.assertEqual(len(names), len(rm.REQUIRED_ARTIFACTS))

    def test_main_returns_nonzero_for_incomplete_dist(self):
        with tempfile.TemporaryDirectory() as tmp:
            dist = self.make_dist(Path(tmp), omit={"tiko-agent-android.apk"})
            self.assertEqual(rm.main(["--dist", str(dist)]), 1)

    def test_release_workflow_contains_every_manifest_artifact(self):
        workflow = (
            Path(__file__).resolve().parents[1]
            / ".github"
            / "workflows"
            / "release.yml"
        ).read_text(encoding="utf-8")
        for name in rm.REQUIRED_ARTIFACTS:
            self.assertIn(name, workflow)


if __name__ == "__main__":
    unittest.main()
