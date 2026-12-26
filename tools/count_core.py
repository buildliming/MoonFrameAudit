"""Count root MoonBit library source only. No tests, CLI, examples, or generated interfaces."""

from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
total = strict = 0
for path in sorted(root.glob("*.mbt")):
    if path.name.endswith(("_test.mbt", "_wbtest.mbt", ".generated.mbt")):
        continue
    lines = [s.strip() for s in path.read_text(encoding="utf-8").splitlines()]
    code = [s for s in lines if s and not s.startswith("//")]
    substantive = [s for s in code if re.search(r"[A-Za-z0-9_]", s)]
    print(f"{path.name:24} {len(code):5} {len(substantive):5}")
    total += len(code)
    strict += len(substantive)
print(f"{'Core MoonBit':24} {total:5} {strict:5}")
print("First column excludes comments and blanks. Second also omits punctuation-only lines.")
if total <= 1000:
    raise SystemExit("Core source must exceed 1000 lines.")
