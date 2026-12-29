"""Render the v0.2 verification record from full cohort evidence and local checks."""
from collections import defaultdict
import json
from pathlib import Path
import re
import subprocess
import sys
from verify_editor import PACKAGES

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
report = json.loads((DOCS / "real-results.json").read_text(encoding="utf-8"))
manifest = json.loads((DOCS / "corpus.json").read_text(encoding="utf-8"))
rows = report["results"]
totals = report["totals"]
if report["failures"] or [r["sha256"] for r in rows] != [r["sha256"] for r in manifest["inputs"]]:
    raise SystemExit("Cohort is incomplete or different")
count = subprocess.check_output([sys.executable, "tools/count_core.py"], cwd=ROOT, text=True)
groups = defaultdict(lambda: [0,0,0])
for name, full, short in re.findall(r"^([^\s]+\.mbt)\s+(\d+)\s+(\d+)$", count, re.M):
    group = str(Path(name).parent)
    bucket = groups[group]
    bucket[0] += 1
    bucket[1] += int(full)
    bucket[2] += int(short)
files, lines, strict = (sum(b[i] for b in groups.values()) for i in range(3))
test = subprocess.check_output(["moon","test","--deny-warn"], cwd=ROOT, text=True, stderr=subprocess.STDOUT)
passed = re.search(r"Total tests: (\d+), passed: (\d+), failed: 0", test)
if not passed or passed[1] != passed[2]:
    raise SystemExit(test)
cases = int(passed[2])
sources = sum(len(list((ROOT/pkg).glob("*.mbt"))) for pkg in PACKAGES)
n = totals["expected_per_mode"]
def table(key):
    data = totals[key]
    return f'{data["hits"]}/{n} | {data["alerts"]} | {data["exact"]}/{len(rows)}'
def sample(row):
    name = row["source"].split("_qcif")[0]
    return f'| {name} | {row["frames"]} | {row["raw"]["hits"]} | {row["lossless_grid"]["hits"]} | {row["transcoded"]["hits"]} | {row["crf23"]["y"]["psnr_db"]:.2f} |'
media = "\n".join(map(sample,rows))
modules = "\n".join(f'| {name if name != "." else "根包"} | {a} | {b} | {c} |'
                    for name,(a,b,c) in sorted(groups.items()))
document = f"""# MoonFrameAudit 0.2.0 验证记录

2026-12-29 使用 MoonBit 1.0.0-rc3+59b6157b9。参见 [Windows 与 Ubuntu 运行日志](https://github.com/buildliming/MoonFrameAudit/actions/runs/52552795300)、[后续 CI](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml?query=branch%3Adefault)、[0.1.0 记录](verification-0.1.0.md)。

## 实拍素材与人工注入

[筛选程序](../tools/corpus.py)遍历 [Xiph 测试库](https://media.xiph.org/video/derf/)表格，纳入标注 300 帧、链接为普通彩色 QCIF、没有额外版权或登录提示的全部条目。使用[固定输入清单](corpus.json)校验 SHA-256。保留筛选结果中的所有文件，原片仅缓存于本地。FFprobe 实际读到 {len(rows)} 段 176 × 144、30000/1001 fps 视频，共 {totals["frames"]:,} 帧。其中 silent 的目录帧数与解码帧数不符，按实际 {rows[-1]["frames"]} 帧完整核验。帧率采用流头，仅用于复现。

[测试脚本](../tools/real_cases.py)在每片帧数的 1/5、2/5、3/5、4/5 处依次执行删除、重复、插入白帧和连续三帧局部覆盖。位置向下取整，整组使用相同规则。每种模式有 {n} 个事件。仅当类别、参考片和交付片的四个边界全部吻合，才算精确命中。偏一帧也计作未精确命中。

| 输入和模式 | 精确命中 | 报出事件数 | 整片完全吻合 |
| --- | ---: | ---: | ---: |
| 原始编辑片，默认 | {table("raw")} |
| 原始编辑片，精确网格 | {table("lossless_grid")} |
| 编辑后 H.264 CRF 23，默认 | {table("transcoded")} |

| 片源 | 帧数 | 默认命中 | 精确网格命中 | 转码命中 | 无编辑转码 Y PSNR（dB） |
| --- | ---: | ---: | ---: | ---: | ---: |
{media}

[第一轮结果](real-baseline.json)保留了低运动片段的漏检。观察到此问题后增加了无损模式，并在完全相同的素材上复验。未对单片调整参数。[完整结果](real-results.json)记录全部期望、输出、同分次数、转码指标和失败清单。此集合参与开发，数字只能描述这组回归用例。它不代表对真实故障频率或未知视频检出率的估计。

- 默认模式在 akiyo 和 container 上漏掉了成对的缺帧和重复帧。转码后 hall_monitor 也出现同类漏检，mother_daughter 和 news 各有一个事件偏移一帧。没有人工编辑、只转码的对照组共报出 {totals["transcode_only_alerts"]} 个事件。
- 每段实拍片均独立注入黑屏、停帧和白屏，验证区间覆盖与去重。自然画面的异常没有人工标注。只改变一个 Cb 样本时，像素指标能定位该帧，亮度网格未报变化。
- 使用 NumPy 独立计算 Y、Cb、Cr 的逐像素误差、最差帧、PSNR 和中心化的分块 SSIM，对照全部 {3*len(rows)} 组通道结果。脚本校验所有输入的索引复用及不等长拒绝行为。
- 为每个原始帧生成一条带原帧号的字幕。独立按编辑位置计算目标时刻，逐字节对比迁移输出和删除记录，共检查 {totals["input_cues_checked"]:,} 条。字幕由程序生成。
- 本地环境采用 {report["ffmpeg"].split(" Copyright")[0]}、Node.js {report["node"]} 和 NumPy {report["numpy"]}。有损定位数据单独记录，编码器版本可能影响结果。

## 自动检查与边界

[Mooncakes](https://mooncakes.io/docs/shunge/moonframeaudit) 于 2026-12-29 发布 0.2.0。发布前，将 Git 源码解包到仓库外，生成的 79 个包内文件与待发布内容逐字节一致。曾在被忽略的 `.work` 内嵌套打包得到 0 个文件，该试验包未发布。发布后使用 `moon view shunge/moonframeaudit@0.2.0` 核对注册表，并在没有本地依赖的临时项目运行 `moon add shunge/moonframeaudit@0.2.0`。四后端静态检查及 JS、Wasm GC 九包调用示例通过。

| 环境 | 项目 | 结果 |
| --- | --- | --- |
| Windows 本机 | 格式、默认与四后端静态检查、打包解压、外部模块接入 | 通过。默认严格检查输出 0 条诊断 |
| Windows 本机 | JS、Wasm、Wasm GC | 每个后端 {cases} 项通过。本机缺少 MSVC |
| Windows CI | 默认 JS、MSVC Native、原生示例 | 两个后端各 {cases} 项通过 |
| Ubuntu CI | Native、Wasm、Wasm GC、JS、FFmpeg、NumPy、安装包和独立消费项目 | 四后端各 {cases} 项通过，实拍分析和独立接入通过 |
| 本地与 Windows CI | 语言服务器一次打开 {sources} 个文件，在 {len(PACKAGES)} 个包注入并撤销内存错误 | 每包均报告并清除了对应诊断 |

[短序列穷举](../tests/oracle_test.mbt)覆盖 3,652 组组合。[跨版本映射测试](../timeline/timeline_test.mbt)遍历 1,024 对编辑掩码。[时钟测试](../timing/timing_test.mbt)在两种跳帧速率下检查整日分钟边界。合成 FFmpeg 测试继续覆盖 CRF 18、灰度、420、422、444、损坏文件与输出防覆盖。算法与使用限制见[说明](algorithm.md)。

## 手写实现

[统计脚本](../tools/count_core.py)计入 {files} 个库实现文件。排除命令行、转发接口、测试、示例、生成接口、空行和注释。纯符号行单列扣除后仍有 {strict:,} 行。

| 包 | 文件 | 实现行 | 再去纯符号行 |
| --- | ---: | ---: | ---: |
{modules}
| 合计 | {files} | **{lines:,}** | **{strict:,}** |

## 复现

使用带 libx264 的 FFmpeg、FFprobe、curl、Python 3.12 和 Node.js 24。下面的命令在仓库根目录执行。对原生后端另需可用的 C 编译器，Windows 使用 MSVC。

```sh
moon fmt --check
moon check --target all --deny-warn
moon test --deny-warn
moon test --target wasm --deny-warn
moon test --target wasm-gc --deny-warn
moon build --target js --release --deny-warn
python tools/verify_editor.py
python tools/verify.py
python -m pip install numpy==2.3.5
python tools/real_cases.py
python tools/count_core.py
moon package --frozen
python tools/check_package.py
python tools/check_install.py --archive
```

实拍运行默认写入 `out/real-results.json`。CI 上传结果 JSON，不上传片源。独立执行 `python tools/check_install.py` 会从 Mooncakes 安装精确版本，并运行九个库包的接入示例。此页由 [release_summary.py](../tools/release_summary.py) 根据已提交的证据生成。AI 参与设计、实现、测试和文档编写，未进行第三方业务验收。
"""
if __name__ == "__main__":
    (DOCS / "verification.md").write_bytes(document.encode("utf-8"))
    print(f"{cases} tests, {lines} core lines, {strict} substantive, {len(rows)} videos")
