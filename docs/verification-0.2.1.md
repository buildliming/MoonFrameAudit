# MoonFrameAudit 0.2.1 验证记录

2026-12-31 在 Windows 上使用 MoonBit 1.0.0-rc3+59b6157b9、Node.js 24.15.0、FFmpeg 9.0.2 和 NumPy 2.3.5。上一版见 [0.2.0 记录](verification.md)。当前分支与版本标签的独立结果见 [GitHub Actions](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml)。

## 本地复查

- JS、Wasm、Wasm GC 各通过 79 项测试，较上一版增加 19 项。四后端严格静态检查与格式检查通过。本机缺少 MSVC，Native 运行由 Windows 和 Ubuntu CI 验证。
- 语言服务器同时打开 56 个 MoonBit 源文件，在 12 个包依次加入并撤销内存中的错误，逐包验证诊断产生和清除。
- [实现统计](../tools/count_core.py)计入 28 个库实现文件，排除测试、接口转发、命令行、示例、生成文件、注释和空行后共 4,162 行。再扣除纯符号行后为 3,314 行。
- 发布包 84 个文件与工作区逐字节核对，在临时目录解包，执行四后端静态检查、Wasm GC 测试和示例、JS 命令行构建。另建临时项目从包接入 9 个库包，运行 JS 和 Wasm GC。版本标签触发的 CI 另从 Mooncakes 安装指定版本。

## 修复和测试

| 复现条件 | 0.2.1 检查 |
| --- | --- |
| 无效阈值、重复使用同一读取器、已读或失败的游标 | 进入首帧前拒绝，检查回调次数和可重试性。验证截断及长短不等的输入无法生成部分结果 |
| 字幕顺序打乱后漏报重叠和短间隔 | 枚举三条字幕的全部六种顺序，同时验证原始序号和乱序提示。另测相同起点、包含和首尾相接 |
| 字幕迁移为每条记录预留的空间过多 | 按实际编号长度计数。迁移与序列化均允许 4,000,000 个 UTF-16 代码单元，多一个即拒绝 |
| 30000/1001 fps 下将 66 至 67 ms 字幕前移一帧 | 默认拒绝零时长输出，加 `--snap` 后输出 0 至 33 ms。验证 UTF-8、多字节文本、非法选项和已有文件保护 |
| 映射中的小数转成浮点后恰好为整数 | 核验原始数字，拒绝近整数和下溢，接受数值为整数的科学记数法 |
| 检测结果同时出现白屏与停帧 | 同一起止点按标签字典序输出。检查覆盖阈值、时间、合并计数及空字段 |
| 细微变化经舍入后与完全相同帧同分 | 主成本相同的路径优先保留更多相同网格。用子序列枚举独立复查 900 对低运动短片，保留原有 3,652 组主成本穷举和 1,024 对映射组合 |

## 覆盖率

[统计程序](../tools/check_coverage.py)在新建的临时项目运行 JS 覆盖测试，避免旧版跟踪数据污染结果。计数单位是 MoonBit 插桩点。只汇总库实现，CLI 和示例由独立进程验证。CI 要求总覆盖比例不低于 0.2.0 且不存在有插桩点却完全未命中的库文件。

| 范围 | [0.2.0](coverage-0.2.0.json) | [0.2.1](coverage-0.2.1.json) |
| --- | ---: | ---: |
| 库合计 | 1,442 / 1,721（83.79%） | 1,655 / 1,780（92.98%） |
| inspect/export.mbt | 0 / 39 | 39 / 39 |
| metrics/export.mbt | 0 / 43 | 43 / 43 |
| metrics/pool.mbt | 25 / 63 | 64 / 67 |
| timeline/selection.mbt | 37 / 53 | 53 / 53 |

## 完整实拍回归与对照

[固定片源清单](corpus.json)包括 8 段 Xiph QCIF 实拍，共 2,551 帧。程序统一在各片 1/5、2/5、3/5、4/5 处注入缺帧、重复、插入白帧和连续三帧局部替换。每种模式 32 个事件，类别及两侧的起止边界均正确才计为精确命中。每片只编码一次编辑版本，三个程序读取同一文件。每个输入的摘要、逐片命中、漏报、额外事件和失败列表见[完整记录](real-results-0.2.1.json)。

| 同一批输入 | 0.2.0 | 同分时最小化累计亮度差的试验版 | 0.2.1 |
| --- | ---: | ---: | ---: |
| 原片编辑，默认 | 28/32 | 28/32 | 28/32 |
| 原片编辑，无损网格 | 32/32 | 32/32 | 32/32 |
| H.264 CRF 23 编辑片，默认 | 24/32 | 23/32 | 24/32 |
| 无编辑转码对照组告警 | 0 | 0 | 0 |

试验版在 coastguard 和 silent 各少命中一处，在 mother_daughter 多命中一处。发布版缩小了同分规则的适用范围，在该组实拍输入中与 0.2.0 的逐片事件列表完全一致。默认模式在 akiyo 和 container 上仍会漏掉缺帧和重复帧。转码后默认模式共报出 26 个事件，其中 24 个精确匹配。编码器和平台变化会影响结果。

8 段片源的每一帧都在原始 176 × 144 和左上角裁剪的 173 × 141 两种尺寸下，与同一段无编辑转码结果逐通道比较。NumPy 独立复核 48 组通道汇总，包括奇数尺寸的 87 × 71 色度平面、边缘残块权重、最差帧、误差、PSNR 和分块 SSIM。另对每个原始帧生成一条字幕，按编辑位置独立计算迁移结果并逐字节核对 2,551 条输入对应的输出。

测试集参与了开发，不能据此估计未知片源的检出率。字幕与故障由程序生成，未对自然事件进行人工标注，也未经第三方业务验收。AI 参与设计、代码、验证与说明编写。试验采用统一规则，保留了未采用方案的结果和可复现补丁。

## 复现

在包含 0.2.0 历史的 0.2.1 代码目录执行。准备 Node.js 24、Python 3.12、支持 libx264 的 FFmpeg、FFprobe、curl、Git 和上述 MoonBit 工具链。首次运行需要下载素材，缓存文件会按清单核验。

```sh
moon fmt --check
moon check --target all --deny-warn
moon test --deny-warn
moon test --target wasm --deny-warn
moon test --target wasm-gc --deny-warn
python tools/verify_editor.py
python tools/count_core.py
python tools/check_coverage.py
moon build --target js --release --deny-warn
python tools/verify.py
python -m pip install numpy==2.3.5
python tools/compare_021.py
moon package --frozen
python tools/check_package.py
python tools/check_install.py --archive
python tools/check_install.py
```

[对照程序](../tools/compare_021.py)在临时目录编译 0.2.0 和[未采用方案](absolute-error-experiment.patch)，写入 `out/real-0.2.1.json`。单独运行 `python tools/real_cases.py` 仅评估当前版本，输出 `out/real-results.json`。覆盖结果保存在 `out/coverage.json`。
