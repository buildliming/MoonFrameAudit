"""Install the released version from Mooncakes in a new module and exercise all APIs."""
from pathlib import Path
import re
import subprocess
import tempfile
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
manifest = (ROOT / "moon.mod").read_text(encoding="utf-8")
version = re.search(r'^version = "([^"]+)"', manifest, re.M)[1]
module = "shunge/moonframeaudit"

pkg = """import {
  "shunge/moonframeaudit" @audit,
  "shunge/moonframeaudit/frames",
  "shunge/moonframeaudit/timing",
  "shunge/moonframeaudit/pixels",
  "shunge/moonframeaudit/metrics",
  "shunge/moonframeaudit/inspect",
  "shunge/moonframeaudit/y4m",
  "shunge/moonframeaudit/timeline",
  "shunge/moonframeaudit/captions",
}

pkgtype(kind: "executable")
"""

program = '''///|
fn main raise {
  let fps = @frames.Rate::new(25,1)
  let format = @audit.Format::new(16,12,fps)
  let layout = @y4m.Layout::new(format,chroma="mono")
  let pixels = @pixels.Plane::new(Bytes::make(192,65)[:],16,12)
  let file = layout.preamble + layout.record(pixels)
  let cursor = @y4m.Cursor::from_bytes(file)
  assert_true(cursor.is_fresh())
  let left = cursor.index()
  assert_false(cursor.is_fresh())
  let right = @audit.read_y4m(file[:])
  assert_eq(@metrics.measure(pixels,pixels).score.mse,0.0)
  assert_eq(@inspect.scan(left).frames,1)
  let map = @timeline.EditMap::from_report(@audit.audit_grid(left,right))
  let (a,b) = map.paired_tracks(left,right)
  assert_eq(@audit.audit(a,b).counts.matched,1)
  let ticks = @timing.ticks_at_frame(fps,1,hz=1000)
  let cue = @captions.Cue::new(0L,ticks,"OK")
  let export_result = @captions.transfer(map,[cue])
  assert_eq(export_result.cues[0].end_ms,40L)
  println("Installed package passed all nine imports")
}
'''

with tempfile.TemporaryDirectory(prefix="mfa-consumer-") as temp:
    base = Path(temp)
    path = base / "consumer"
    path.mkdir()
    (path / "moon.mod").write_text('name = "local/consumer"\nversion = "0.0.1"\n', encoding="utf-8")
    (path / "moon.pkg").write_text(pkg, encoding="utf-8")
    (path / "main.mbt").write_text(program, encoding="utf-8")
    def moon(*args):
        subprocess.run(["moon", *args], cwd=path, check=True)
    if sys.argv[1:] == ["--archive"]:
        archive = ROOT / "_build" / "publish" / f"shunge-moonframeaudit-{version}.zip"
        with zipfile.ZipFile(archive) as package:
            package.extractall(base / "lib")
        (base / "moon.work").write_text('members = ["consumer", "lib"]\n', encoding="utf-8")
        with (path / "moon.mod").open("a", encoding="utf-8") as f:
            f.write('import { "' + module + '@' + version + '" }\n')
    else:
        moon("add", f"{module}@{version}")
    resolved = (path / "moon.mod").read_text(encoding="utf-8")
    if module not in resolved or version not in resolved or "path =" in resolved:
        raise RuntimeError(f"Unexpected resolution: {resolved}")
    print(resolved, flush=True)
    moon("tree")
    moon("check", "--target", "all", "--deny-warn")
    moon("run", ".", "--target", "wasm-gc")
    moon("run", ".", "--target", "js")
