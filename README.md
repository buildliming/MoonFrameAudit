# MoonFrameAudit

[![CI](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml/badge.svg)](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml) · [中文申报书](项目申报书.pdf) · [选题调研](docs/scope.md) · [算法与限制](docs/algorithm.md) · [验证记录](docs/verification.md) · [MIT](LICENSE)

**比较同一段视频的两个版本，找出缺帧、重复帧、插入帧和局部画面变化。** 比如交付片先少了一帧，再多出一帧，片长恰好没变。MoonFrameAudit 先恢复两版画面的对应关系，再报告各自的帧号、时间和变化位置。

Pure MoonBit, reference-based video quality control. Align two constant-rate frame sequences, locate edits, transfer frame markers, and review spatial changes. The core uses only the MoonBit standard library.

![测试片四段差异与第 65、66 帧的亮度网格](docs/review.png)

## 一分钟复现

下载仓库后，用浏览器打开 [docs/review.html](docs/review.html)。页面自带一份测试结果，选中任意差异即可查看两侧定位点。页面离线工作，不上传文件。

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

## 接入 MoonBit

在本仓库内可直接查看 [example](example/main.mbt)。该示例使用 `"shunge/moonframeaudit" @audit` 导入核心库。模块名是源码标识，此处按仓库检出方式运行。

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
- `Track::index_bytes` 保存索引。`IndexView::open` 校验后可以按帧访问或按区间载入。完整接口见[根包](pkg.generated.mbti)与[帧输入包](frames/pkg.generated.mbti)。

## 验证与边界

用 Python 3 和带有 libx264 的 FFmpeg 重建测试片。默认使用临时目录。如需保留测试片，在 `verify.py` 后追加 `--keep out/demo`，目录名须尚未存在。

```sh
moon build --target js --release --deny-warn
python tools/verify.py
python tools/verify_editor.py
python tools/count_core.py
```

视频验证脚本独立编辑 90 帧参考片，检查四处已知改动、H.264 往返、索引复用和错误处理。编辑器检查会同时打开各包的源文件，在内存中逐包注入并撤销错误，验证语言服务器能报告和清除诊断。详情与预期数据见[验证记录](docs/verification.md)。

两侧必须具有相同的恒定帧率，画面顺序整体保持一致。网格仅比较亮度，纯色度变化和格内相互抵消的细节可能漏检。重复画面可能存在多种同分解释。窗口边缘、镜头重排、可变帧率和调色差异需要人工判断。
