"""Fetch every eligible 300-frame color QCIF source. Do not redistribute video."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import shutil

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".work" / "real-v2"
MANIFEST = ROOT / "docs" / "corpus.json"
BASE = "https://media.xiph.org/video/derf/"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def select(html):
    paths = []
    for row in re.findall(r"<tr>(.*?)</tr>", html, re.S):
        if not re.search(r"\|\s*300 frames\b", row) or re.search("Copyright|login required", row, re.I):
            continue
        paths.extend(re.findall(r'href="(y4m/[a-z0-9_]+_qcif\.y4m)">QCIF</a>', row))
    return sorted(set(paths))


def download(dest, url):
    # Retry short byte ranges independently on slow or unreliable links.
    common = ["curl", "-fsSL", "--proto", "=https", "--retry", "3",
              "--connect-timeout", "15", "--max-time", "100"]
    head = subprocess.check_output([*common, "-I", url]).decode("latin1")
    size = int(re.findall(r"(?im)^content-length: *(\d+)", head)[-1])
    if not 0 < size <= 32000000:
        raise ValueError(f"Unexpected object size {size}")
    step = 512 * 1024

    def part(start):
        end = min(size, start + step)
        target = dest.with_suffix(f".{start}.chunk")
        if not target.is_file() or target.stat().st_size != end - start:
            subprocess.run([*common, "--range", f"{start}-{end - 1}", "--max-filesize",
                            str(step), "-o", str(target), url], check=True)
        if target.stat().st_size != end - start:
            raise ValueError(f"Short read {target}")
        return target

    with ThreadPoolExecutor(max_workers=3) as pool:
        chunks = list(pool.map(part, range(0, size, step)))
    with dest.open("wb") as out:
        for chunk in chunks:
            with chunk.open("rb") as src:
                shutil.copyfileobj(src, out)
            chunk.unlink()


def fetch(entry):
    name = entry["path"]
    if not re.fullmatch(r"y4m/[a-z0-9_]+_qcif\.y4m", name):
        raise ValueError(name)
    dest = CACHE / Path(name).name
    if not dest.is_file():
        tmp = dest.with_suffix(".part")
        download(tmp, BASE + name)
        if not 0 < tmp.stat().st_size <= 32000000 or not tmp.read_bytes().startswith(b"YUV4MPEG2 "):
            raise ValueError(f"Not a complete QCIF source: {name}")
        tmp.replace(dest)
    actual = digest(dest)
    if actual != entry.get("sha256", actual):
        raise ValueError(f"Checksum mismatch for {name}, original left intact")
    print(name, actual, flush=True)
    return {"path": name, "sha256": actual}


def acquire(record=False):
    CACHE.mkdir(parents=True, exist_ok=True)
    if record:
        source = CACHE / "source.html"
        if not source.exists():
            subprocess.run(["curl", "-fsSL", "--proto", "=https", BASE, "-o", str(source)], check=True)
        entries = [{"path": p} for p in select(source.read_text(encoding="utf-8"))]
    else:
        entries = json.loads(MANIFEST.read_text(encoding="utf-8"))["inputs"]
    if not entries:
        raise RuntimeError("No qualifying media")
    print("Cohort:", [e["path"] for e in entries], flush=True)
    with ThreadPoolExecutor(max_workers=3) as pool:
        rows = list(pool.map(fetch, entries))
    if record:
        doc = {"source": BASE, "catalog_sha256": digest(source), "inputs": rows}
        with MANIFEST.open("x", encoding="utf-8") as f:
            f.write(json.dumps(doc, indent=2) + "\n")
    return [CACHE / Path(e["path"]).name for e in rows]


if __name__ == "__main__":
    acquire(sys.argv[1:] == ["--record"])
