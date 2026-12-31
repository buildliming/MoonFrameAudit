"""Replay the 0.2.1 tie-break experiment using identical edits and encodes."""
import io
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

from verify import ROOT, CLI

BASE = "6f45964b8b26ee14923db84768feacd30c2926f1"


def build(folder, target):
    subprocess.run(["moon", "build", "--release", "--target", "js", "--deny-warn"],
                   cwd=folder, check=True)
    shutil.copyfile(folder / CLI.relative_to(ROOT), target)


def main():
    if not __debug__:
        raise SystemExit("Enable assertions")
    if 'version = "0.2.1"' not in (ROOT / "moon.mod").read_text(encoding="utf-8"):
        raise SystemExit("Run from the v0.2.1 checkout with the 0.2.0 commit available")
    with tempfile.TemporaryDirectory(prefix="mfa-paired-") as temp:
        base = Path(temp) / "baseline"
        variant = Path(temp) / "experiment"
        old = Path(temp) / "v020.js"
        experimental = Path(temp) / "near.js"
        previous = subprocess.check_output(["git", "archive", "--format=zip", BASE], cwd=ROOT)
        with zipfile.ZipFile(io.BytesIO(previous)) as archive:
            archive.extractall(base)
        build(base, old)
        subprocess.run(["moon", "package", "--frozen"], cwd=ROOT, check=True)
        with zipfile.ZipFile(ROOT / "_build/publish/shunge-moonframeaudit-0.2.1.zip") as archive:
            archive.extractall(variant)
        subprocess.run(["git", "apply", "--no-index", "--unidiff-zero",
                        ROOT / "docs/absolute-error-experiment.patch"], cwd=variant, check=True)
        build(variant, experimental)
        subprocess.run(["moon", "build", "--release", "--target", "js", "--deny-warn"],
                       cwd=ROOT, check=True)
        subprocess.run([sys.executable, "-u", ROOT / "tools/real_cases.py",
                        "--report", ROOT / "out/real-0.2.1.json",
                        "--compare-cli", old, "--compare-cli", experimental], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
