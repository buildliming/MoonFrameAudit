"""Collect MoonBit JS coverage points for library files, independently of CLI tests."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def collect(root):
    # A previous run can leave traces with the same module name but
    # different source locations. Keep instrumentation away from _build.
    packages = [root, *(p.parent for p in root.glob("*/moon.pkg")
                        if not p.parent.name.startswith(".")), root / "cmd" / "audit"]
    with tempfile.TemporaryDirectory(prefix="mfa-coverage-") as folder:
        clean = Path(folder)
        shutil.copyfile(root / "moon.mod", clean / "moon.mod")
        for pkg in packages:
            dst = clean / pkg.relative_to(root)
            dst.mkdir(parents=True, exist_ok=True)
            for source in [pkg / "moon.pkg", *pkg.glob("*.mbt")]:
                shutil.copyfile(source, dst / source.name)
        run = subprocess.run(["moon", "coverage", "analyze", "--", "-f", "full_summary"],
                             cwd=clean, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             encoding="utf-8", errors="replace")
    if run.returncode:
        raise SystemExit(run.stdout)
    files = {}
    for name, hit, total in re.findall(r"^(.+?\.mbt):\s*(\d+)/(\d+)\s*$", run.stdout, re.M):
        path = name.strip().replace("\\", "/").removeprefix("./")
        if path in files:
            raise SystemExit(f"Duplicate file in coverage summary: {path}")
        files[path] = {"covered": int(hit), "total": int(total)}
    overall = re.search(r"^Total:\s*(\d+)/(\d+)", run.stdout, re.M)
    if not overall or [sum(v[k] for v in files.values()) for k in ("covered", "total")] != [
            int(x) for x in overall.groups()]:
        raise SystemExit(f"Unexpected coverage format:\n{run.stdout}")
    expected = {file.relative_to(root).as_posix()
                for pkg in packages
                if pkg.relative_to(root).as_posix() not in ("tests", "example", "cmd/audit")
                for file in pkg.glob("*.mbt")
                if not file.name.endswith(("_test.mbt", "_wbtest.mbt", ".generated.mbt"))}
    library = {k: files[k] for k in sorted(expected & files.keys())}
    if expected - files.keys() or not library:
        raise SystemExit(f"Missing coverage data: {sorted(expected - files.keys())}")
    return {
        "module_version": re.search(r'^version = "(.+)"', (root / "moon.mod").read_text(
            encoding="utf-8"), re.M)[1],
        "backend": "js", "unit": "MoonBit instrumentation points",
        "covered": sum(v["covered"] for v in library.values()),
        "total": sum(v["total"] for v in library.values()),
        "files": library,
        "excluded": sorted(files.keys() - expected),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--output", type=Path, default=ROOT / "out" / "coverage.json")
    parser.add_argument("--record-only", action="store_true", help="collect historical baseline")
    args = parser.parse_args()
    report = collect(args.root.resolve())
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_bytes((json.dumps(report, indent=2) + "\n").encode("utf-8"))
    hit, total = report["covered"], report["total"]
    if not total:
        raise SystemExit("No library coverage points")
    print(f"Library: {hit}/{total} MoonBit points ({hit/total:.2%})")
    if not args.record_only:
        baseline = json.loads((ROOT / "docs" / "coverage-0.2.0.json").read_text(encoding="utf-8"))
        missed = [k for k, v in report["files"].items() if v["total"] and not v["covered"]]
        if missed or hit * baseline["total"] < baseline["covered"] * total:
            raise SystemExit(f"Library below 0.2.0 coverage or untested files: {missed}")


if __name__ == "__main__":
    main()
