"""Validate the actual publication archive in isolation, with no repository files."""
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
manifest = (ROOT / "moon.mod").read_text(encoding="utf-8")
version = re.search(r'^version = "([^"]+)"', manifest, re.M)[1]
archive = ROOT / "_build" / "publish" / f"shunge-moonframeaudit-{version}.zip"


def run(cwd, *args):
    subprocess.run(args, check=True, cwd=cwd)


with tempfile.TemporaryDirectory(prefix="mfa-published-") as temp:
    dst = Path(temp)
    with zipfile.ZipFile(archive) as package:
        names = set(package.namelist())
        if len(names) != len(package.namelist()):
            raise ValueError("Duplicate zip entries")
        banned = {".work", ".github", ".git", "out", "tools", "_build", "docs", ".."}
        for path in names:
            parts = Path(path).parts
            if (Path(path).is_absolute() or banned.intersection(parts)
                    or path.endswith((".pdf", ".mp4", ".mfi", ".y4m"))):
                raise ValueError(f"Unexpected file: {path}")
            source = ROOT / path
            if not source.is_file() or source.read_bytes() != package.read(path):
                raise ValueError(f"Different content in archive: {path}")
        for descriptor in [ROOT / "moon.pkg", *ROOT.glob("*/moon.pkg"), ROOT / "cmd/audit/moon.pkg"]:
            if descriptor.parent.name.startswith("."):
                continue
            for source in [descriptor, *descriptor.parent.glob("*.mbt"), *descriptor.parent.glob("*.mbti")]:
                relative = source.relative_to(ROOT).as_posix()
                if relative not in names:
                    raise ValueError(f"Source missing from archive: {relative}")
        for name in ("moon.mod", "moon.pkg", "README.md", "LICENSE", "cmd/audit/moon.pkg",
                     "example/main.mbt", "pkg.generated.mbti"):
            if name not in names:
                raise ValueError(f"Incomplete publication: {name}")
        package.extractall(dst)
    run(dst, "moon", "check", "--target", "all", "--deny-warn")
    run(dst, "moon", "test", "--target", "wasm-gc", "--deny-warn")
    run(dst, "moon", "run", "example", "--target", "wasm-gc")
    run(dst, "moon", "build", "--release", "--target", "js", "--deny-warn")
    run(dst, "node", "_build/js/release/build/cmd/audit/audit.js", "--help")
    print(f"Verified {archive.name}, {len(names)} entries")
