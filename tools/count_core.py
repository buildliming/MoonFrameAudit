"""Count handwritten library implementations only. Exclude tests, demos and facade."""

from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
total = strict = 0
packages = [root] + [p.parent for p in root.glob("*/moon.pkg")
                     if p.parent.name not in ("example", "tests") and not p.parent.name.startswith(".")]
sources = [path for package in packages for path in package.glob("*.mbt")]
for path in sorted(sources):
    if path == root / "input.mbt" or path.name.endswith(("_test.mbt", "_wbtest.mbt", ".generated.mbt")):
        continue
    lines = [s.strip() for s in path.read_text(encoding="utf-8").splitlines()]
    code = [s for s in lines if s and not s.startswith(("//", "pub using "))]
    substantive = [s for s in code if re.search(r"[A-Za-z0-9_]", s)]
    print(f"{path.relative_to(root).as_posix():24} {len(code):5} {len(substantive):5}")
    total += len(code)
    strict += len(substantive)
print(f"{'Core MoonBit':24} {total:5} {strict:5}")
print("First column excludes comments and blanks. Second also omits punctuation-only lines.")
if total < 4000:
    raise SystemExit("Expected at least 4000 handwritten implementation lines.")
