# MoonFrameAudit 0.2.0 验证记录

2026-12-29 使用 MoonBit 1.0.0-rc3+59b6157b9。参见 [Windows 与 Ubuntu 运行日志](https://github.com/buildliming/MoonFrameAudit/actions/runs/52552795300)、[后续 CI](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml?query=branch%3Adefault)、[0.1.0 记录](verification-0.1.0.md)。

## 实拍素材与人工注入

[筛选程序](../tools/corpus.py)遍历 [Xiph 测试库](https://media.xiph.org/video/derf/)表格，纳入标注 300 帧、链接为普通彩色 QCIF、没有额外版权或登录提示的全部条目。使用[固定输入清单](corpus.json)校验 SHA-256。保留筛选结果中的所有文件，原片仅缓存于本地。FFprobe 实际读到 8 段 176 × 144、30000/1001 fps 视频，共 2,551 帧。其中 silent 的目录帧数与解码帧数不符，按实际 451 帧完整核验。帧率采用流头，仅用于复现。

[测试脚本](../tools/real_cases.py)在每片帧数的 1/5、2/5、3/5、4/5 处依次执行删除、重复、插入白帧和连续三帧局部覆盖。位置向下取整，整组使用相同规则。每种模式有 32 个事件。仅当类别、参考片和交付片的四个边界全部吻合，才算精确命中。偏一帧也计作未精确命中。

| 输入和模式 | 精确命中 | 报出事件数 | 整片完全吻合 |
| --- | ---: | ---: | ---: |
| 原始编辑片，默认 | 28/32 | 28 | 6/8 |
| 原始编辑片，精确网格 | 32/32 | 32 | 8/8 |
| 编辑后 H.264 CRF 23，默认 | 24/32 | 26 | 3/8 |

| 片源 | 帧数 | 默认命中 | 精确网格命中 | 转码命中 | 无编辑转码 Y PSNR（dB） |
| --- | ---: | ---: | ---: | ---: | ---: |
| akiyo | 300 | 2 | 4 | 2 | 41.69 |
| coastguard | 300 | 4 | 4 | 4 | 35.02 |
| container | 300 | 2 | 4 | 2 | 38.36 |
| foreman | 300 | 4 | 4 | 4 | 36.96 |
| hall_monitor | 300 | 4 | 4 | 2 | 38.95 |
| mother_daughter | 300 | 4 | 4 | 3 | 40.11 |
| news | 300 | 4 | 4 | 3 | 38.74 |
| silent | 451 | 4 | 4 | 4 | 38.64 |

[第一轮结果](real-baseline.json)保留了低运动片段的漏检。观察到此问题后增加了无损模式，并在完全相同的素材上复验。未对单片调整参数。[完整结果](real-results.json)记录全部期望、输出、同分次数、转码指标和失败清单。此集合参与开发，数字只能描述这组回归用例。它不代表对真实故障频率或未知视频检出率的估计。

- 默认模式在 akiyo 和 container 上漏掉了成对的缺帧和重复帧。转码后 hall_monitor 也出现同类漏检，mother_daughter 和 news 各有一个事件偏移一帧。没有人工编辑、只转码的对照组共报出 0 个事件。
- 每段实拍片均独立注入黑屏、停帧和白屏，验证区间覆盖与去重。自然画面的异常没有人工标注。只改变一个 Cb 样本时，像素指标能定位该帧，亮度网格未报变化。
- 使用 NumPy 独立计算 Y、Cb、Cr 的逐像素误差、最差帧、PSNR 和中心化的分块 SSIM，对照全部 24 组通道结果。脚本校验所有输入的索引复用及不等长拒绝行为。
- 为每个原始帧生成一条带原帧号的字幕。独立按编辑位置计算目标时刻，逐字节对比迁移输出和删除记录，共检查 2,551 条。字幕由程序生成。
- 本地环境采用 ffmpeg version 9.0.2-full_build-www.gyan.dev、Node.js v24.15.0 和 NumPy 2.3.5。有损定位数据单独记录，编码器版本可能影响结果。

## 自动检查与边界

[Mooncakes](https://mooncakes.io/docs/shunge/moonframeaudit) 于 2026-12-29 发布 0.2.0。发布前，将 Git 源码解包到仓库外，生成的 79 个包内文件与待发布内容逐字节一致。曾在被忽略的 `.work` 内嵌套打包得到 0 个文件，该试验包未发布。发布后使用 `moon view shunge/moonframeaudit@0.2.0` 核对注册表，并在没有本地依赖的临时项目运行 `moon add shunge/moonframeaudit@0.2.0`。四后端静态检查及 JS、Wasm GC 九包调用示例通过。

| 环境 | 项目 | 结果 |
| --- | --- | --- |
| Windows 本机 | 格式、默认与四后端静态检查、打包解压、外部模块接入 | 通过。默认严格检查输出 0 条诊断 |
| Windows 本机 | JS、Wasm、Wasm GC | 每个后端 60 项通过。本机缺少 MSVC |
| Windows CI | 默认 JS、MSVC Native、原生示例 | 两个后端各 60 项通过 |
| Ubuntu CI | Native、Wasm、Wasm GC、JS、FFmpeg、NumPy、安装包和独立消费项目 | 四后端各 60 项通过，实拍分析和独立接入通过 |
| 本地与 Windows CI | 语言服务器一次打开 51 个文件，在 12 个包注入并撤销内存错误 | 每包均报告并清除了对应诊断 |

[短序列穷举](../tests/oracle_test.mbt)覆盖 3,652 组组合。[跨版本映射测试](../timeline/timeline_test.mbt)遍历 1,024 对编辑掩码。[时钟测试](../timing/timing_test.mbt)在两种跳帧速率下检查整日分钟边界。合成 FFmpeg 测试继续覆盖 CRF 18、灰度、420、422、444、损坏文件与输出防覆盖。算法与使用限制见[说明](algorithm.md)。

## 手写实现

[统计脚本](../tools/count_core.py)计入 28 个库实现文件。排除命令行、转发接口、测试、示例、生成接口、空行和注释。纯符号行单列扣除后仍有 3,229 行。

| 包 | 文件 | 实现行 | 再去纯符号行 |
| --- | ---: | ---: | ---: |
| 根包 | 5 | 791 | 629 |
| captions | 3 | 433 | 346 |
| frames | 4 | 579 | 450 |
| inspect | 2 | 400 | 323 |
| metrics | 3 | 441 | 367 |
| pixels | 3 | 354 | 283 |
| timeline | 3 | 437 | 343 |
| timing | 3 | 414 | 333 |
| y4m | 2 | 201 | 155 |
| 合计 | 28 | **4,050** | **3,229** |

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
