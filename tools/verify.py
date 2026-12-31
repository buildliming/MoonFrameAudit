"""Exercise the release CLI against an independently edited FFmpeg test clip."""

import argparse
import csv
import io
import json
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/release/build/cmd/audit/audit.js"
WIDTH, HEIGHT = 320, 180
AREA = WIDTH * HEIGHT
FRAME_BYTES = AREA * 3 // 2


def run(args, code=0):
    p = subprocess.run([str(s) for s in args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode != code:
        raise RuntimeError(f"expected {code}, got {p.returncode} from {args!r}\n"
                           f"{p.stderr.decode(errors='replace')}\n{p.stdout[:800]!r}")
    return p.stdout


def ffmpeg(*args):
    return run(["ffmpeg", "-nostdin", "-v", "error", "-threads", "1", *args])


def audit(a, b, *options, code=0):
    return run(["node", CLI, a, b, *options], code)


def patch(frame):
    """Replace a 4x3 group of cells by a contrasting rectangle."""
    out = bytearray(frame)
    for cy in range(3, 6):
        for cx in range(4, 8):
            rows = [(cy * 15 + y) * WIDTH + cx * 20 for y in range(15)]
            total = sum(sum(frame[i:i + 20]) for i in rows)
            value = 235 if total < 125 * 300 else 16
            for i in rows:
                out[i:i + 20] = bytes([value]) * 20
    return bytes(out)


def make_pair(folder):
    base, edited = folder / "reference.y4m", folder / "candidate.y4m"
    ffmpeg("-f", "lavfi", "-i", "testsrc2=size=320x180:rate=25",
           "-frames:v", "90", "-pix_fmt", "yuv420p", "-f", "yuv4mpegpipe", base)
    raw = ffmpeg("-i", base, "-pix_fmt", "yuv420p", "-f", "rawvideo", "pipe:1")
    assert len(raw) == FRAME_BYTES * 90
    with edited.open("xb") as out:
        out.write(b"YUV4MPEG2 W320 H180 F25:1 Ip C420jpeg\n")
        for i in range(90):
            if i == 18:
                continue
            src = raw[i * FRAME_BYTES:(i + 1) * FRAME_BYTES]
            if 65 <= i < 68:
                src = patch(src)
            out.write(b"FRAME\n" + src)
            if i == 40:
                out.write(b"FRAME\n" + src)
            if i == 54:
                out.write(b"FRAME\n" + bytes([235]) * AREA + bytes([128]) * (AREA // 2))
    return base, edited


def anomalies(report):
    return [(r["kind"], r["reference"]["start"], r["reference"]["end"],
             r["candidate"]["start"], r["candidate"]["end"])
            for r in report["runs"] if r["kind"] != "match"]


EXPECTED = [("missing", 18, 19, 18, 18),
            ("repeated", 41, 41, 40, 41),
            ("inserted", 55, 55, 55, 56),
            ("changed", 65, 68, 66, 69)]


def verify_pair(report):
    assert report["schema"] == "moonframeaudit/1"
    observed = anomalies(report)
    assert observed == EXPECTED, observed
    assert report["counts"] == dict(matched=86, changed=3, missing=1, inserted=1, repeated=1)
    proof = next(r["evidence"] for r in report["runs"] if r["kind"] == "changed")
    assert proof["changed_cells"] == 12
    assert proof["regions"][0]["candidate"] == [80, 45, 160, 90]
    assert len(proof["reference_hex"]) == len(proof["candidate_hex"]) == 384
    for row in report["runs"]:
        for side in ("reference", "candidate"):
            span = row[side]
            for bound in ("start", "end"):
                assert span[bound + "_ms"] == span[bound] * 40


def cli_checks(folder, base, edited):
    assert json.loads(audit(base, base, "--fail-on-change"))["counts"]["matched"] == 90
    body = audit(base, edited, "--fail-on-change", "--thumbnails", code=3)
    report = json.loads(body)
    print("Known edits:", anomalies(report))
    verify_pair(report)
    cache = folder / "reference.mfi"
    run(["node", CLI, "--index", base, cache])
    assert cache.stat().st_size == 32 + 192 * 90
    assert audit(cache, edited, "--thumbnails") == body
    run(["node", CLI, "--index", base, cache], code=1)
    bad_index = folder / "bad.mfi"
    bad_index.write_bytes(cache.read_bytes()[:-1])
    audit(bad_index, edited, code=1)
    print("Reused frame index produced a byte-identical report.")
    plain = audit(base, edited)
    assert b"reference_hex" not in plain
    rows = list(csv.DictReader(io.StringIO(audit(base, edited, "--issues-csv").decode())))
    assert [r["kind"] for r in rows] == [e[0] for e in EXPECTED]
    assert rows[0]["ref_start_ms"] == "720"
    dest = folder / "report.json"
    assert not audit(base, edited, "--output", dest, "--thumbnails")
    assert dest.read_bytes() == body
    audit(base, edited, "--output", dest, code=1)
    assert dest.read_bytes() == body
    before = base.read_bytes()
    audit(base, edited, "--output", base, code=1)
    assert base.read_bytes() == before
    truncated = folder / "truncated.y4m"
    truncated.write_bytes(before[:-1])
    audit(base, truncated, code=1)
    audit(base, edited, "--window", "0", code=1)
    audit(base, edited, "--csv", "--thumbnails", code=2)
    audit(base, edited, "--cell", "0", code=2)
    audit(base, edited, "--gap", "999999999999999999999", code=2)
    audit(base, edited, "--window", "1", "--window", "3", code=2)
    audit(base, edited, "--unknown", code=2)
    audit(base, edited, "--exact-grid", "--mean", "3", code=2)
    audit(base, edited, "--map", "--csv", code=2)
    audit("--metrics", base, truncated, code=1)
    audit("--metrics", "not-a-file.y4m", base, code=1)
    audit("--inspect", truncated, code=1)
    audit("--retime", base, edited, dest, code=1)
    assert dest.read_bytes() == body
    print("CLI errors, CSV, clocks, geometry and no-overwrite checks passed.")


def retime_checks(folder):
    edits, source, dest = [folder / name for name in ("ntsc.json", "in.srt", "out.srt")]
    # 30000/1001 has boundaries at 0, 33 and 67 ms. Moving the last
    # millisecond of frame 1 to frame 0 collapses the unsnapped cue.
    data = dict(schema="moonframeaudit/map/1", source_frames=2, target_frames=1,
                rate=[30000, 1001], links=[[1, 0, 1, False]])
    text = json.dumps(data)
    edits.write_text(text, encoding="utf-8")
    cue = "\ufeff1\r\n00:00:00,066 --> 00:00:00,067\r\n字幕🎞\r\n\r\n".encode()
    source.write_bytes(cue)
    audit("--retime", edits, source, dest, code=1)
    audit("--retime", edits, source, dest, "--bad", code=2)
    audit("--retime", edits, source, dest, "--snap", "--snap", code=2)
    assert not dest.exists()
    log = json.loads(audit("--retime", edits, source, dest, "--snap"))
    assert log["emitted"] == 1 and log["decisions"][0]["outcome"] == "adjusted"
    assert "字幕" not in json.dumps(log, ensure_ascii=False)
    audit("--retime", edits, source, dest, "--snap", code=1)
    assert dest.read_bytes() == "1\n00:00:00,000 --> 00:00:00,033\n字幕🎞\n\n".encode()
    assert source.read_bytes() == cue
    badout = folder / "rejected.srt"
    source.write_bytes(cue.replace("字幕".encode(), b"\xff"))
    audit("--retime", edits, source, badout, "--snap", code=1)
    source.write_bytes(cue)
    edits.write_text(text.replace("30000,", "30000.00000000000000001,"), encoding="utf-8")
    audit("--retime", edits, source, badout, "--snap", code=1)
    assert not badout.exists()
    print("NTSC rounding, --snap, UTF-8 and exact map integer checks passed.")


def codec_checks(folder, base, edited):
    # Only the uncompressed Y4M streams enter MoonFrameAudit.
    for src in (base, edited):
        mp4 = src.with_suffix(".mp4")
        decoded = folder / (src.stem + "-decoded.y4m")
        ffmpeg("-i", src, "-c:v", "libx264", "-threads", "1", "-crf", "18", mp4)
        ffmpeg("-i", mp4, "-pix_fmt", "yuv420p", "-f", "yuv4mpegpipe", decoded)
        report = json.loads(audit(base, decoded, "--thumbnails"))
        print(f"H.264 CRF 18 ({src.name}):", anomalies(report))
        if src == base:
            assert report["counts"]["matched"] == 90
        else:
            verify_pair(report)
    for pix_fmt in ("gray", "yuv422p", "yuv444p"):
        path = folder / (pix_fmt + ".y4m")
        ffmpeg("-i", base, "-pix_fmt", pix_fmt, "-f", "yuv4mpegpipe", path)
        assert json.loads(audit(path, path))["counts"]["matched"] == 90
        raw = json.loads(audit("--metrics", path, path))
        assert raw["y"]["score"]["psnr_db"] is None
        assert (raw["cb"] is None) == (pix_fmt == "gray")
        audit("--metrics", base, path, code=1)
        assert json.loads(audit("--metrics", base, path, "--luma-only"))["cb"] is None
    print("FFmpeg mono, 4:2:0, 4:2:2 and 4:4:4 reads passed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", type=Path, help="create a new directory for the sample files")
    opts = parser.parse_args()
    if not __debug__:
        raise SystemExit("Run without Python optimization so assertions are enabled.")
    if not CLI.exists():
        raise SystemExit("Run moon build --release --target js first.")
    with tempfile.TemporaryDirectory(prefix="moonframeaudit-") as temp:
        folder = opts.keep or Path(temp)
        if opts.keep:
            folder.mkdir(parents=True, exist_ok=False)
        base, edited = make_pair(folder)
        cli_checks(folder, base, edited)
        retime_checks(folder)
        codec_checks(folder, base, edited)
    print("PASS")


if __name__ == "__main__":
    main()
