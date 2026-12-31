#!/usr/bin/env python3
"""Restore the exact iOS build inputs from immutable release assets."""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
PIN = json.loads((ROOT / "release/ios-bundled.json").read_text())
TAG = PIN["tag"]
ORIGINS = (
    "https://d3nmsqi4n72idj.cloudfront.net/ios",
    "https://github.com/wuwangzhang1216/congcong-school/releases/download",
)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def restore(item):
    path, expected = item
    if path.exists() and digest(path) == expected:
        return
    if path.exists():
        raise ValueError(f"Preserving locally modified {path}. Move it aside to restore {TAG}.")
    # Never install partial downloads or silently accept another release.
    for origin in ORIGINS:
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
            tmp = Path(f.name)
        try:
            result = subprocess.run([
                "curl", "--fail", "--silent", "--show-error", "--location",
                "--proto", "=https", "--retry", "2", "--connect-timeout", "12",
                "--max-time", "300", "-o", str(tmp), f"{origin}/{TAG}/{path.name}",
            ])
            if result.returncode == 0 and digest(tmp) == expected:
                tmp.chmod(0o644)
                os.link(tmp, path)
                print("Restored", path.name, flush=True)
                return
        finally:
            tmp.unlink()
    raise RuntimeError(f"Could not download and verify {path.name} for {TAG}")


def main():
    voices = RES / "SchoolVoices"
    files = {}
    for name, sha in PIN["files"].items():
        path = voices / "manifest.json" if name == "SchoolVoices-manifest.json" else RES / name
        if name.endswith(".json"):
            if digest(path) != sha:
                raise ValueError(f"{path} does not match {TAG}")
        else:
            files[path] = sha
    manifest = json.loads((voices / "manifest.json").read_text())
    for name, sha in manifest["artifacts"].items():
        if Path(name).name != name:
            raise ValueError(name)
        files[voices / name] = sha
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        list(pool.map(restore, files.items()))
    print(f"{TAG}: verified {len(files)} bundles and voice files")


if __name__ == "__main__":
    main()
