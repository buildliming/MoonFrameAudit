# 验证记录

2026-12-27 复测。编译器和语言服务器均为 MoonBit 1.0.0-rc3+59b6157b9，模块版本为 0.1.0。

## 已验证环境

| 位置 | 检查 | 结果 |
| --- | --- | --- |
| Windows 本地 | `moon fmt --check`、`moon check --deny-warn`、`moon check --target all --deny-warn`、`moon build --deny-warn` | 通过，默认检查输出 0 条诊断 |
| Windows 本地 | 默认 JS、Wasm、Wasm GC 分别运行 `moon test` | 各 31 项通过 |
| Windows 本地 | 语言服务器同时打开 23 个源文件 | 5 个包分别报告并清除了测试错误 |
| Windows 本地 | Native 编译 | 本机仅有 MinGW 8.1，缺少 MSVC，未计入本机通过项 |
| [GitHub Actions，Windows](https://github.com/buildliming/MoonFrameAudit/actions/runs/52119447162) | 提交 `60e5701`，使用 MSVC | JS、Native 各 31 项通过，语言服务器检查和原生示例通过 |
| [GitHub Actions，Ubuntu](https://github.com/buildliming/MoonFrameAudit/actions/runs/52119447162) | 提交 `60e5701` | Native、JS、Wasm、Wasm GC 各 31 项通过。FFmpeg 对照、接口检查和打包通过 |
| Windows 本地 | `moon package --frozen` 后在独立目录解压 | 四后端静态检查、JS 与 Wasm GC 各 31 项、五帧示例和 JS 入口四段 CSV 均通过 |
| Windows 本地，12 月 26 日 | Chrome 桌面 1200 像素及移动视口 390 像素 | 检查默认示例、区间切换、筛选、载入 JSON、错误提示与页面宽度。见[桌面预览](review.png) |

CI 固定 SDK 并在每次推送时执行。可在 [default 分支工作流](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml?query=branch%3Adefault)查看后续提交的结果。

## 工具链与编辑器回归

初次在本机直接运行 `moon check --deny-warn --output-json` 时，用户环境的编译器为 0.10.14，语言服务器为 0.10.11。项目内独立 SDK 采用 RC3。旧工具链共报 141 条诊断，包括严格模式下按错误处理的警告。

| 诊断码 | 数量 | 现象 |
| --- | ---: | --- |
| 4032 | 125 | 无法识别 `Int32` |
| 0042 | 2 | 未知的 `#derive` 属性 |
| 4018 | 5 | 无法找到派生的 `Eq` 实现 |
| 4015 | 1 | 缺少 `BytesView::strip_suffix` |
| 4085 | 1 | 无法识别 `capacity~` 参数 |
| 0002 | 7 | 报告常量未使用 |

统一编译器、标准库和语言服务器后，上述六类诊断全部消失。保留了 `--deny-warn`。另在 Windows 上复现了多文件同时打开时 `moon-lsp` 启动 `moonc.exe` 失败。将帧输入和黑盒测试分别移入独立包，缩小单包编译请求。默认目标改为 JS，使检查包含仅支持 JS 的命令行包。

[编辑器回归脚本](../tools/verify_editor.py)通过标准输入输出调用真实的 `moon-lsp`。它同时打开源码，依次在各包的内存缓冲区中引用一个未定义名称，确认收到错误后再撤销改动，并等待诊断清零。若语言服务器未响应，测试会超时失败。此检查覆盖语言服务协议，未模拟 VS Code 的窗口操作。

## 算法与异常输入

- [穷举对照](../tests/oracle_test.mbt)独立枚举长度 1 到 4 的二值亮度序列，全组合覆盖 3,652 组可行输入和窗口，核对最小代价、是否同分、每步坐标与终点守恒。
- [分块读取](../tests/stream_test.mbt)覆盖所有二段切分点与逐字节输入、损坏尾部和错误后的终止行为。[索引测试](../tests/index_test.mbt)逐一截断前缀并注入错误字段。[帧输入测试](../tests/track_test.mbt)检查追加帧后既有缩略图视图的边界。
- [空间区域](../tests/regions_test.mbt)、[时间段](../tests/report_test.mbt)、[双向映射](../tests/mapping_test.mbt)和[导出格式](../tests/export_test.mbt)分别检查相邻与对角连通、不同分辨率、空锚点、代表帧、CSV 列数和默认隐去缩略图。

## FFmpeg 对照

Windows 实测使用 FFmpeg 9.0.2、Node.js 24.15.0。由 [tools/verify.py](../tools/verify.py) 生成 testsrc2 参考片，320 × 180 像素、25 fps、90 帧。脚本在原始 YUV 数据上独立注入四处编辑，交付片为 91 帧。断言使用预先确定的期望区间。

| 差异 | 参考片帧段 | 交付片帧段 | 交付片起点 |
| --- | --- | --- | --- |
| 缺帧 | [18, 19) | [18, 18) | 720 ms |
| 重复 | [41, 41) | [40, 41) | 1,600 ms |
| 插入 | [55, 55) | [55, 56) | 2,200 ms |
| 局部变化 | [65, 68) | [66, 69) | 2,640 ms |

原始交付片和经 H.264 CRF 18 编解码的交付片都得到上表结果，定位到 12 个变化格，范围为横向 [80, 160)、纵向 [45, 90)。参考片仅经同参数转码时，90 帧全部匹配。静止画面的重复位置存在一次同分选择。90 帧参考索引占 17,312 字节，复用该索引后与直接读取 Y4M 的报告逐字节一致。其他检查覆盖 mono、420、422、444、输出防覆盖、错误输入及自动化退出码。

可在仓库根目录复现。需要 Python 3、启用 libx264 的 FFmpeg 和 Node.js。配置好原生编译器后，可额外运行 `moon test --target native --deny-warn`。

```sh
moon check --target all --deny-warn
moon test --deny-warn
moon test --target wasm --deny-warn
moon test --target wasm-gc --deny-warn
moon build --target js --release --deny-warn
python tools/verify.py
python tools/verify_editor.py
python tools/count_core.py
moon package --frozen
```

## 核心代码与可追溯性

[统计脚本](../tools/count_core.py)只计根包和 `frames/` 下九个手写实现文件，排除转发接口的 `input.mbt`、自动生成接口、测试、命令行、示例、运行记录和文档。去掉注释和空行后为 **1,298 行**，进一步去掉仅含符号的行后为 **1,020 行**。

| 文件 | 去空行及注释 | 再去纯符号行 |
| --- | ---: | ---: |
| alignment.mbt | 161 | 130 |
| export.mbt | 119 | 91 |
| frames/format.mbt | 171 | 133 |
| frames/index.mbt | 118 | 93 |
| frames/stream.mbt | 169 | 128 |
| frames/track.mbt | 96 | 77 |
| mapping.mbt | 91 | 70 |
| regions.mbt | 131 | 103 |
| report.mbt | 242 | 195 |

AI 参与了选题检索、MoonBit 实现、测试脚本和说明编写。可通过[公开提交](https://github.com/buildliming/MoonFrameAudit/commits/default/)、[算法说明](algorithm.md)、穷举校验与 FFmpeg 验证检查相关决定。未做大规模真实业务素材评估。合成测试结果不能用来推断任意素材的检出率。
