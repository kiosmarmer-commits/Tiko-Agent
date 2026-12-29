#!/usr/bin/env python3
import argparse
import hashlib
import sys
from pathlib import Path

BINARY_ARTIFACTS = {
    "linux-x64": (
        "tiko-linux-x64",
        "agentd-linux-x64",
        "simpul-linux-x64",
    ),
    "darwin-arm64": (
        "tiko-darwin-arm64",
        "agentd-darwin-arm64",
        "simpul-darwin-arm64",
    ),
    "windows-x64": (
        "tiko-windows-x64.exe",
        "agentd-windows-x64.exe",
        "simpul-windows-x64.exe",
    ),
}

NATIVE_ARTIFACTS = (
    "tiko-agent-android.apk",
    "tiko-desktop-linux-x64.zip",
    "tiko-desktop-macos-arm64.zip",
    "tiko-desktop-windows-x64.zip",
)

REQUIRED_ARTIFACTS = tuple(
    artifact
    for artifacts in BINARY_ARTIFACTS.values()
    for artifact in artifacts
) + NATIVE_ARTIFACTS


def validate_dist(dist: Path) -> None:
    missing = []
    for name in REQUIRED_ARTIFACTS:
        path = dist / name
        if not path.is_file() or path.stat().st_size == 0:
            missing.append(name)
    if missing:
        raise ValueError("artifact release tidak lengkap: " + ", ".join(missing))


def write_checksums(dist: Path) -> None:
    validate_dist(dist)
    files = sorted(
        path
        for path in dist.iterdir()
        if path.is_file() and path.name != "SHA256SUMS"
    )
    lines = []
    for path in files:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        lines.append(f"{digest}  {path.name}")
    (dist / "SHA256SUMS").write_text(
        "\n".join(lines) + "\n", encoding="utf-8"
    )


def main(argv=None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dist", type=Path, required=True)
    parser.add_argument("--write-sums", action="store_true")
    args = parser.parse_args(argv)
    dist = args.dist.resolve()
    try:
        if args.write_sums:
            write_checksums(dist)
        else:
            validate_dist(dist)
    except (OSError, ValueError) as error:
        print(f"GAGAL: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
