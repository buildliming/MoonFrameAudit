"""Evaluate every pinned Xiph source. Save results, including non-matching edits."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import subprocess
import tempfile
import traceback

import numpy as np

from corpus import ROOT, acquire, digest
from verify import CLI, anomalies, audit, ffmpeg, run

W, H = 176, 144
AREA = W * H
SIZE = AREA * 3 // 2


def decode(path):
    raw = ffmpeg("-i", path, "-map", "0:v:0", "-fps_mode", "passthrough",
                 "-pix_fmt", "yuv420p", "-f", "rawvideo", "pipe:1")
    return np.frombuffer(raw, dtype=np.uint8).reshape((-1, SIZE))


def write(path, rows, width=W, height=H):
    with path.open("xb") as f:
        f.write(f"YUV4MPEG2 W{width} H{height} F30000:1001 Ip C420jpeg\n".encode())
        for frame in rows:
            f.write(b"FRAME\n")
            f.write(frame.tobytes())
    return path


def transcode(src):
    dest = src.with_suffix(".mp4")
    out = src.with_name(src.stem + "-decoded.y4m")
    ffmpeg("-i", src, "-c:v", "libx264", "-threads", "1", "-crf", "23",
           "-fps_mode", "passthrough", dest)
    ffmpeg("-i", dest, "-pix_fmt", "yuv420p", "-fps_mode", "passthrough",
           "-f", "yuv4mpegpipe", out)
    return out


def altered(rows):
    # Same four fractional positions and same operation for every input.
    a, b, c, d = (len(rows) * k // 5 for k in (1, 2, 3, 4))
    expected = [("missing", a, a+1, a, a),
                ("repeated", b+1, b+1, b, b+1),
                ("inserted", c, c, c, c+1),
                ("changed", d, d+3, d+1, d+4)]
    result = []
    for i, sample in enumerate(rows):
        if i == a:
            continue
        if i == c:
            card = np.full_like(sample, 128)
            card[:AREA] = 255
            result.append(card)
        if d <= i < d+3:
            sample = sample.copy()
            patch = sample[:AREA].reshape(H, W)[48:84, 55:99]
            patch[:] = 235 if patch.mean() < 126 else 16
        result.append(sample)
        if i == b:
            result.append(sample)
    return result, expected


def srt_time(i):
    # Absolute boundaries for the independently verified 30000/1001 rate.
    ms = (i * 1001 * 1000 + 15000) // 30000
    return f"00:00:{ms // 1000:02d},{ms % 1000:03d}"


def check_captions(folder, src, edited, n):
    # Give every original frame a distinct, one-frame caption. This
    # oracle is derived from edit positions and not from the audit path.
    cuts = folder / "edits.json"
    captions = folder / "input.srt"
    result = folder / "retimed.srt"
    audit(src, edited, "--exact-grid", "--map", "--output", cuts)
    a, b, c = (k*n//5 for k in (1, 2, 3))
    records, expected = [], []
    for i in range(n):
        text = f"帧 {i}"
        records.append(f"{i+1}\n{srt_time(i)} --> {srt_time(i+1)}\n{text}\n\n")
        if i == a:
            continue
        j = i - int(i > a) + int(i > b) + int(i >= c)
        expected.append(f"{len(expected)+1}\n{srt_time(j)} --> {srt_time(j+1)}\n{text}\n\n")
    captions.write_bytes("".join(records).encode())
    log = json.loads(audit("--retime", cuts, captions, result))
    assert log["deleted"] == 1 and log["emitted"] == n - 1
    assert log["decisions"][a]["outcome"] == "deleted"
    assert result.read_bytes() == "".join(expected).encode("utf-8")
    audit("--retime", cuts, captions, result, code=1)
    return n


def block_score(x, y):
    # Independent, vectorized reference using centered pixels, not raw moments.
    n, h, w = x.shape
    if h % 8 or w % 8:
        # Four rectangular groups: interior, right, bottom, corner.
        # Each group may have a different tile area.
        def partitions(size):
            full = size - size % 8
            if full:
                yield 0, full, 8
            if full < size:
                yield full, size, size - full

        total = 0.
        for t, b, bh in partitions(h):
            for l, r, bw in partitions(w):
                def group(z):
                    data = z[:, t:b, l:r].reshape(n, -1, bh, (r-l)//bw, bw)
                    return data.transpose(0, 1, 3, 2, 4).reshape(-1, bh*bw)
                total += (b-t)*(r-l)*centered_score(group(x), group(y))
        return total / (h*w)

    def tiles(z):
        return z.reshape(n, h//8, 8, w//8, 8).transpose(0, 1, 3, 2, 4).reshape(-1, 64)
    return centered_score(tiles(x), tiles(y))


def centered_score(a, b):
    u, v = a.mean(axis=1), b.mean(axis=1)
    ca, cb = a - u[:, None], b - v[:, None]
    contrast = (2 * (ca * cb).mean(axis=1) + 58.5225) / (
        (ca * ca + cb * cb).mean(axis=1) + 58.5225)
    return ((2 * u * v + 6.5025) / (u*u + v*v + 6.5025) * contrast).mean()


def planes(w, h):
    cw, ch = (w + 1)//2, (h + 1)//2
    return (("y", 0, h, w), ("cb", w*h, ch, cw), ("cr", w*h + cw*ch, ch, cw))


def crop(rows, width, height):
    # Keep a common top-left origin to avoid a chroma phase change.
    chunks = []
    for (_, start, h, w), (_, _, th, tw) in zip(planes(W, H), planes(width, height), strict=True):
        channel = rows[:, start:start+h*w].reshape((-1, h, w))
        chunks.append(channel[:, :th, :tw].reshape(len(rows), -1))
    return np.concatenate(chunks, axis=1)


def reference_metrics(a, b, got, width=W, height=H):
    result = {}
    for key, start, h, w in planes(width, height):
        def channel(data):
            return data[:, start:start+h*w].reshape((-1, h, w)).astype(np.float64)
        sse = sae = bias = above = exact = peak = 0
        total = 0.
        per_frame = []
        for i in range(0, len(a), 16):
            x, y = channel(a[i:i+16]), channel(b[i:i+16])
            d = y - x
            squared = (d*d).sum(axis=(1, 2))
            per_frame.extend(squared)
            sse += int(squared.sum())
            sae += int(np.abs(d).sum())
            bias += int(d.sum())
            above += int(np.count_nonzero(d))
            exact += int((squared == 0).sum())
            peak = max(peak, int(np.abs(d).max()))
            total += len(x) * block_score(x, y)
        row = got[key]
        assert (row["width"], row["height"]) == (w, h)
        score = row["score"]
        assert row["frames"] == len(a) and row["exact_frames"] == exact
        assert row["worst_frame"]["index"] == int(np.argmax(per_frame))
        n = len(a)*h*w
        assert score["samples"] == n and score["peak"] == peak
        assert score["above"] == above and int(score["squared"]) == sse
        assert int(score["signed_sum"]) == bias and int(score["absolute"]) == sae
        for name, ref in [("bias", bias/n), ("mae", sae/n), ("mse", sse/n),
                          ("block_ssim", total/len(a))]:
            assert math.isclose(score[name], ref, abs_tol=1e-10, rel_tol=1e-10), (name, score[name], ref)
        if sse:
            db = 10 * math.log10(255**2 * n / sse)
            assert abs(score["psnr_db"] - db) < 1e-9
        else:
            assert score["psnr_db"] is None
        result[key] = {k: score[k] for k in ("samples", "squared", "psnr_db", "block_ssim")}
    return result


def edit_scores(report, expected):
    observed = anomalies(report)
    want, got = Counter(expected), Counter(observed)
    return {"observed": observed, "exact": observed == expected,
            "hits": (want & got).total(), "alerts": len(observed),
            "missing": list((want - got).elements()), "unexpected": list((got - want).elements()),
            "ties": report["alignment"]["ties"]}


def evaluate(src, folder, compare):
    info = json.loads(run(["ffprobe", "-v", "error", "-select_streams", "v:0",
                          "-count_frames", "-show_entries",
                          "stream=width,height,pix_fmt,r_frame_rate,nb_read_frames",
                          "-of", "json", src]))["streams"][0]
    assert (info["width"], info["height"], info["pix_fmt"], info["r_frame_rate"]) == (
        W, H, "yuv420p", "30000/1001")
    data = decode(src)
    count = len(data)
    assert count == int(info["nb_read_frames"])
    out = {"source": src.name, "sha256": digest(src), "frames": count}
    cache = folder / "source.mfi"
    run(["node", CLI, "--index", src, cache])
    unchanged = json.loads(audit(cache, src, "--fail-on-change"))
    assert unchanged["counts"]["matched"] == count
    assert not anomalies(unchanged)
    inspection = audit("--inspect", src)
    assert audit("--inspect", cache) == inspection
    out["source_findings"] = len(json.loads(inspection)["findings"])
    # This is a signal test. Naturally occurring findings are retained.
    q = data.copy()
    q[10:17, :AREA] = 16
    q[40:50] = q[40].copy()
    q[75:80, :AREA] = 235
    test = write(folder/"inspect.y4m", q)
    scan = json.loads(audit("--inspect", test))
    covered = set()
    for item in scan["findings"]:
        assert 0 <= item["start"] < item["end"] <= count
        covered.update(range(item["start"], item["end"]))
    assert len(covered) == scan["flagged_frames"]
    for name, start, end in (("black", 10, 17), ("freeze", 40, 50), ("white", 75, 80)):
        assert any(item["kind"] == name and item["start"] <= start and item["end"] >= end
                   for item in scan["findings"]), (name, src.name)
    out["signal_intervals_covered"] = 3
    # A single Cb change must bypass luma-only audit but affect raw metrics.
    color = data.copy()
    color[count//2, AREA+1] ^= 64
    patch = write(folder/"chroma.y4m", color)
    chroma = json.loads(audit("--metrics", src, patch))
    assert chroma["cb"]["score"]["squared"] == "4096"
    assert chroma["cb"]["score"]["above"] == 1
    assert chroma["cb"]["worst_frame"]["index"] == count//2
    assert chroma["y"]["exact_frames"] == chroma["cr"]["exact_frames"] == count
    assert json.loads(audit("--metrics", src, patch, "--luma-only"))["cb"] is None
    assert not anomalies(json.loads(audit(src, patch)))
    out["chroma_only_detected"] = True
    original = write(folder/"base.y4m", data)
    decoded = transcode(original)
    decoded_pixels = decode(decoded)
    out["decoded_sha256"] = digest(decoded)
    assert len(decoded_pixels) == count
    out["crf23"] = reference_metrics(data, decoded_pixels, json.loads(audit("--metrics", src, decoded)))
    w, h = W - 3, H - 3
    x, y = crop(data, w, h), crop(decoded_pixels, w, h)
    odd_a, odd_b = write(folder/"odd.y4m", x, w, h), write(folder/"odd-dec.y4m", y, w, h)
    out["odd_crop"] = {"width": w, "height": h, "frames": count,
                       "scores": reference_metrics(x, y, json.loads(audit("--metrics", odd_a, odd_b)), w, h)}
    out["unmodified_transcode_alerts"] = anomalies(json.loads(audit(cache, decoded)))
    changes, expected = altered(data)
    edited = write(folder/"edited.y4m", changes)
    out["input_cues_checked"] = check_captions(folder, cache, edited, count)
    audit("--metrics", src, edited, code=1)
    assert audit(src, edited) == audit(cache, edited)
    out["expected"] = expected
    out["comparisons"] = [
        {"unmodified_transcode_alerts": anomalies(json.loads(run(["node", cli, cache, decoded])))}
        for cli in compare
    ]
    for mode, video, flags in (("raw", edited, ()), ("lossless_grid", edited, ("--exact-grid",)),
                               ("transcoded", transcode(edited), ())):
        report = json.loads(audit(cache, video, *flags))
        assert report["reference"]["frames"] == count
        assert report["candidate"]["frames"] == count + 1
        out[mode] = edit_scores(report, expected)
        out[mode]["input_sha256"] = digest(video)
        for cli, entry in zip(compare, out["comparisons"], strict=True):
            other = json.loads(run(["node", cli, cache, video, *flags]))
            entry[mode] = edit_scores(other, expected)
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=ROOT / "out" / "real-results.json")
    parser.add_argument("--compare-cli", type=Path, action="append", default=[],
                        help="also evaluate a trusted local audit.js on the identical edits")
    args = parser.parse_args()
    if not __debug__ or not CLI.is_file():
        raise SystemExit("Enable assertions and build the JS release first")
    sources = acquire()
    rows = []
    failures = []
    for src in sources:
        try:
            with tempfile.TemporaryDirectory(prefix="mfa-real-") as folder:
                row = evaluate(src, Path(folder), args.compare_cli)
            print(src.name, row["frames"], "raw", row["raw"], "CRF23", row["transcoded"], flush=True)
            rows.append(row)
        except Exception:
            failures.append({"source": src.name, "error": traceback.format_exc()})
            print(failures[-1], flush=True)
    totals = {"sources": len(sources), "completed": len(rows), "frames": sum(r["frames"] for r in rows),
              "input_cues_checked": sum(r["input_cues_checked"] for r in rows),
              "odd_crop_frames": sum(r["odd_crop"]["frames"] for r in rows),
              "expected_per_mode": len(rows)*4,
              "transcode_only_alerts": sum(len(r["unmodified_transcode_alerts"]) for r in rows)}
    for mode in ("raw", "lossless_grid", "transcoded"):
        totals[mode] = {k: sum(row[mode][k] for row in rows) for k in ("exact", "hits", "alerts")}
    comparisons = []
    for i, cli in enumerate(args.compare_cli):
        comparison = {"file": cli.name, "sha256": digest(cli)}
        comparison["transcode_only_alerts"] = sum(
            len(r["comparisons"][i]["unmodified_transcode_alerts"]) for r in rows)
        for mode in ("raw", "lossless_grid", "transcoded"):
            comparison[mode] = {k: sum(r["comparisons"][i][mode][k] for r in rows)
                                for k in ("exact", "hits", "alerts")}
        comparisons.append(comparison)
    report = {"ffmpeg": run(["ffmpeg", "-version"]).decode().splitlines()[0],
              "cli_sha256": digest(CLI), "comparisons": comparisons,
              "node": run(["node", "-v"]).decode().strip(), "numpy": np.__version__,
              "totals": totals, "results": rows, "failures": failures}
    args.report.parent.mkdir(exist_ok=True, parents=True)
    args.report.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(totals)
    print(comparisons)
    if failures or len(rows) != len(sources):
        raise SystemExit("Incomplete cohort, see failures")
    # Re-encoded localization is descriptive. Encoder versions differ.
    # Lossless edit script regression is checked against all pinned sources.
    if totals["lossless_grid"]["exact"] != len(sources):
        raise SystemExit("Uncompressed edit localization regression, see results")
    if totals["transcode_only_alerts"]:
        raise SystemExit("Unexpected alerts on unedited CRF23 controls, see results")
    baseline = json.loads((ROOT/"docs"/"real-baseline.json").read_text(encoding="utf-8"))
    for current, previous in zip(rows, baseline["results"], strict=True):
        expected = Counter(map(tuple, previous["expected"]))
        previous_alerts = Counter(map(tuple, previous["raw"]["observed"]))
        current_alerts = Counter(current["raw"]["observed"])
        if (current["sha256"] != previous["sha256"] or Counter(current["expected"]) != expected
                or (expected & previous_alerts) - current_alerts or current_alerts - expected):
            raise SystemExit("Default mode regression or cohort mismatch")


if __name__ == "__main__":
    main()
