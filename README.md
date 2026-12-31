# MoonFrameAudit

[![CI](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml/badge.svg?branch=default)](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml) · [Mooncakes](https://mooncakes.io/docs/shunge/moonframeaudit) · [申报书（0.2.0）](https://github.com/buildliming/MoonFrameAudit/blob/default/项目申报书.pdf) · [选题调研](https://github.com/buildliming/MoonFrameAudit/blob/default/docs/scope.md) · [算法与限制](https://github.com/buildliming/MoonFrameAudit/blob/default/docs/algorithm.md) · [验证记录](https://github.com/buildliming/MoonFrameAudit/blob/default/docs/verification-0.2.1.md) · [MIT](https://github.com/buildliming/MoonFrameAudit/blob/default/LICENSE)

**比较同一段视频的两个版本，找出缺帧、重复帧、插入帧和局部画面变化。** 比如交付片先少了一帧，再多出一帧，片长恰好没变。MoonFrameAudit 先恢复两版画面的对应关系，再报告各自的帧号、时间和变化位置。

Pure MoonBit, reference-based video quality control. Align two constant-rate frame sequences, locate edits, transfer frame markers, and review spatial changes. The core uses only the MoonBit standard library.

## 作为库安装

在已有 MoonBit 模块中运行 `moon add shunge/moonframeaudit@0.2.1`。在调用方的 `moon.pkg` 中按需导入。以下示例使用根包，完整代码见下方「接入 MoonBit」。

```moonbit
import {
  "shunge/moonframeaudit" @audit,
}
```

| 使用场景 | 导入路径（相对 `shunge/moonframeaudit`） | 入口 |
| --- | --- | --- |
| 比较两版视频，处理缺失、重复和局部改动 | 根包 | `audit`、`audit_grid`、`Report::project` |
| 保存缩略图索引，分块解析亮度数据 | `/frames` | `Reader`、`Track`、`IndexView` |
| 处理有行填充的平面、相机打包格式、高位深输入 | `/pixels` | `Plane`、`from_packed`、`from_words` |
| 按帧读取和写出 8 位 Y4M，保留色度 | `/y4m` | `Cursor::next`、`Layout::record` |
| 指标计算、比较色差和生成误差图 | `/metrics` | `measure`、`Pool`、`compare_streams` |
| 单片检查黑白屏、停帧、跳变、闪帧 | `/inspect` | `scan`、`Detector::push` |
| 转换时钟、跳帧时间码和非均匀时间戳 | `/timing` | `rescale`、`Timecode`、`Stamps` |
| 串联多轮剪辑，迁移片段或审核标记 | `/timeline` | `EditMap::from_report`、`then_map` |
| 迁移字幕、检查重叠并记录丢弃原因 | `/captions` | `parse_srt`、`transfer`、`check` |

![测试片四段差异与第 65、66 帧的亮度网格](https://raw.githubusercontent.com/buildliming/MoonFrameAudit/default/docs/review.png)

## 一分钟复现

以下命令在仓库根目录运行。下载仓库后，用浏览器打开 `docs/review.html`。页面自带一份测试结果，选中任意差异即可查看两侧定位点。页面离线工作，不上传文件。

代码按 **MoonBit 1.0.0-rc3+59b6157b9** 验证。核心库和示例支持 Native、JS、Wasm 与 Wasm GC。默认目标为 JS，普通 `moon check` 也会检查命令行入口。JS 测试和命令行使用 Node.js 24。

```sh
git clone https://github.com/buildliming/MoonFrameAudit.git
cd MoonFrameAudit
moon check --deny-warn
moon test --deny-warn
moon run example --target wasm-gc
```

示例比较两个等长的五帧序列，预期发现参考片第 1 帧缺失、交付片第 3 帧重复。帧号从 0 开始。

### 排查编辑器报错

如果大批 `Int32`、`#derive` 或标准库方法被标红，先在编辑器终端运行 `moon version --all` 和 `moon-lsp --version`。比较 **moonc** 与 **moon-lsp** 两行的版本。命令行工具 `moon` 有自己的版本号。用[官方安装程序](https://www.moonbitlang.com/download)同步 SDK 后，可在 [VS Code 命令面板](https://docs.moonbitlang.com/en/stable/toolchain/vscode/index.html)运行 `MoonBit: Restart MoonBit language server`。Windows 下的 `.\tools\moon.ps1` 只为当前命令选用 `.work/sdk`，不会切换编辑器的语言服务器。

Windows 本机运行 `moon test --target native` 需配置 [MSVC 和 Windows SDK](https://docs.moonbitlang.com/en/stable/toolchain/moon/package.html)。仅装 MinGW 时可使用默认 JS 目标或 `moon test --target wasm-gc`。

## 核验本地视频

命令行读取 8 位 Y4M 文件或本项目的 `.mfi` 索引。对于相同恒定帧率的 MP4，可先用 FFmpeg 将两边解码到相同的亮度范围。保留原始帧次序，避免中间自动补帧。

```sh
ffmpeg -i source.mp4 -map 0:v:0 -an -fps_mode passthrough -pix_fmt yuv420p -f yuv4mpegpipe reference.y4m
ffmpeg -i export.mp4 -map 0:v:0 -an -fps_mode passthrough -pix_fmt yuv420p -f yuv4mpegpipe candidate.y4m
moon run cmd/audit --target js -- reference.y4m candidate.y4m --thumbnails --output check.json
```

在离线页面选择“打开 JSON 报告”，载入 `check.json`。默认 JSON 省略缩略图。加上 `--thumbnails` 后，每个画面变化段附带一对代表帧的 16 × 12 灰度网格。报告与索引仍可能泄露画面内容，请按原片的敏感程度保管。

审核多份交付片时，可以保存一次参考索引。对同一版本同时导出适合表格筛选的差异清单。

```sh
moon run cmd/audit --target js -- --index reference.y4m reference.mfi
moon run cmd/audit --target js -- reference.mfi candidate.y4m --issues-csv --output issues.csv
```

| 选项 | 用途 | 默认值 |
| --- | --- | --- |
| `--window` | 两侧已消费帧数之差的绝对值上限，0 到 128 | 12 |
| `--exact-grid` | 对未转码素材使用网格编辑距离，不能与 `--mean`、`--cell`、`--gap` 或 `--repeat` 混用 | 关闭 |
| `--map` | 导出不带缩略图的帧对应表，可供字幕迁移使用 | 关闭 |
| `--gap` | 一帧未配对成本，1 到 256 | 48 |
| `--mean` | 平均亮度差阈值，1 到 255 | 6 |
| `--cell` | 单格亮度差阈值，1 到 255 | 24 |
| `--repeat` | 判为额外重复帧时，和前一交付帧每格允许的最大差，0 到 255 | 3 |
| `--csv`、`--issues-csv` | 输出全部区间或仅差异区间 | JSON |
| `--output FILE` | 只创建新文件，拒绝覆盖原片及已有报告 | 标准输出 |
| `--fail-on-change` | 存在差异时先写出报告再设置进程退出码 3 | 关闭 |

自动化流程建议直接调用编译出的 Node 入口。退出码 0 表示执行成功，1 表示文件或核验错误，2 表示用法错误，3 表示按要求拦截有差异的结果。

```sh
moon build --target js --release --deny-warn
node _build/js/release/build/cmd/audit/audit.js reference.mfi candidate.y4m --fail-on-change
```

### 选择核验方式

原片经过有损转码时，用默认模式对齐。无损剪辑中，低运动镜头的细微差别可能不足以抵消两次增删的成本，可选 `--exact-grid`。两种模式均以 16 × 12 亮度网格判断画面对应。只想检查一条视频时，使用 `--inspect`。

```sh
moon run cmd/audit --target js -- --inspect reference.mfi
moon run cmd/audit --target js -- reference.mfi candidate.y4m --exact-grid --map --output edits.json
moon run cmd/audit --target js -- --retime edits.json original.srt delivery.srt
```

`--retime` 只创建新的 UTF-8 字幕文件，标准输出逐条列出迁移决定。默认跳过删除内容，在目标新增区间拆分字幕。默认保留帧内毫秒偏移。如果提示取整后字幕时长为零，可在命令末尾追加 `--snap`，将本次迁移的所有字幕扩展到整帧边界。复核同分路径和镜头边界后再交付。离线页面仅加载常规双片报告。

若视频帧数、帧率及尺寸一致，且时间线已对齐，可逐像素比较各个平面。默认要求色度布局兼容。加 `--luma-only` 可只比较亮度。

```sh
moon run cmd/audit --target js -- --metrics reference.y4m transcoded.y4m
```

输出包括 MAE、MSE、PSNR、亮度或色度偏差、峰值坐标和分块 SSIM。完全一致时 PSNR 记为 `null`，序列 PSNR 从累计平方误差计算。高位深输入可先用 `pixels.from_words` 转成 8 位，指标也在转换后的精度上计算。

## 接入 MoonBit

在可执行包中使用上面的 `@audit` 导入。另有[完整示例](https://github.com/buildliming/MoonFrameAudit/tree/default/example)。

```moonbit
fn main raise {
  let rate = @audit.Rate::new(30000, 1001)
  let format = @audit.Format::new(16, 12, rate)
  let a = @audit.Track::new(format)
  let b = @audit.Track::new(format)
  for y in [10, 60, 110, 160, 210] {
    a.push_luma(Bytes::make(192, y.to_byte())[:])
  }
  for y in [10, 110, 160, 160, 210] {
    b.push_luma(Bytes::make(192, y.to_byte())[:])
  }
  let result = @audit.audit(a, b)
  assert_true(result.locate(Reference, 2) is Some(Counterpart(1, Match)))
  println(result.csv(issues_only=true))
}
```

- 已经解码的帧使用 `push_luma` 或 `push_rgba`，行跨度按字节计算。RGBA 忽略透明度，请先合成到所需背景。
- 大文件可将任意大小的 Y4M 数据块传给 `Reader::feed`，读完后调用一次 `finish`。也可用 `read_y4m` 处理内存数据。
- `align` 返回完整编辑步骤。`audit` 聚合连续区间，`compare_frames` 可复查任意帧对。`Report::project` 将审核区间映射到另一侧，无法对应的部分会得到空区间。
- `Track::index_bytes` 保存索引。`IndexView::open` 校验后可以按帧访问或按区间载入。各包的 `pkg.generated.mbti` 列出完整接口。

## 验证与边界

用 Python 3 和带有 libx264 的 FFmpeg 重建测试片。默认使用临时目录。如需保留测试片，在 `verify.py` 后追加 `--keep out/demo`，目录名须尚未存在。

```sh
moon build --target js --release --deny-warn
python tools/verify.py
python tools/verify_editor.py
python tools/count_core.py
python tools/check_coverage.py
```

程序在 [Xiph 实拍测试集](https://media.xiph.org/video/derf/)的 8 段视频共 2,551 帧中按相同比例注入 32 处改动。无损网格模式精确定位 32 处，默认模式精确定位 28 处，本机 H.264 CRF 23 转码后默认模式精确定位 24 处。转码结果会受编码器和运行环境影响。另对所有帧执行了 173 × 141 奇数尺寸裁剪，使用 NumPy 复核三个通道的指标。以上为开发回归集结果。条件、漏检和逐片输出见[验证记录](https://github.com/buildliming/MoonFrameAudit/blob/default/docs/verification-0.2.1.md)。

复现实拍回归需要 Python 3.12、NumPy、curl、FFmpeg 与 FFprobe。脚本首次运行从来源站点获取素材，核验 SHA-256 后写入本地缓存。原始视频不随包分发。

```sh
python -m pip install numpy==2.3.5
python tools/real_cases.py
```

两侧必须具有相同的恒定帧率，画面顺序整体保持一致。网格仅比较亮度，纯色度变化和格内相互抵消的细节可能漏检。重复画面可能存在多种同分解释。窗口边缘、镜头重排、可变帧率和调色差异需要人工判断。
