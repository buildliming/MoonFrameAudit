# 验证记录

检测日期为 2026-12-26。项目采用 MoonBit 1.0.0-rc3+59b6157b9，模块版本为 0.1.0。

## 已验证环境

| 位置 | 检查 | 结果 |
| --- | --- | --- |
| Windows 本地 | `moon fmt --check`、`moon check --target all --deny-warn` | 通过 |
| Windows 本地 | JS、Wasm、Wasm GC 分别运行 `moon test` | 各 30 项通过 |
| Windows 本地 | 原生编译 | 此 SDK 的 Windows 运行时要求 MSVC，检测到的 MinGW 8.1 未能构建。未计入本机通过项 |
| GitHub Actions，Ubuntu | [核心及申报书版本 0f64295](https://github.com/buildliming/MoonFrameAudit/actions/runs/51971093360) | Native、JS、Wasm、Wasm GC 各 30 项通过。FFmpeg 对照、接口检查和打包通过 |
| Windows 本地 | `moon package --frozen` 后在独立目录解压 | 四后端静态检查、Wasm GC 30 项、五帧示例和 JS 入口四段 CSV 均通过 |
| Windows 本地 | Chrome 桌面 1200 像素及移动视口 390 像素 | 检查默认示例、区间切换、筛选、载入 JSON、错误提示与页面宽度。见[桌面预览](review.png) |

CI 固定 SDK 并在每次推送时执行。[最新工作流记录](https://github.com/buildliming/MoonFrameAudit/actions/workflows/ci.yml) 可核对各次提交的实际结果。以上记录描述开发和测试环境，赛事评审结果由主办方决定。

## 算法与异常输入

- [穷举对照](../oracle_test.mbt)独立枚举长度 1 到 4 的二值亮度序列，全组合覆盖 3,652 组可行输入和窗口，核对最小代价、是否同分、每步坐标与终点守恒。
- [分块读取](../stream_test.mbt)覆盖所有二段切分点与逐字节输入、损坏尾部和错误后的终止行为。[索引测试](../index_test.mbt)逐一截断前缀并注入错误字段。
- [空间区域](../regions_test.mbt)、[时间段](../report_test.mbt)、[双向映射](../mapping_test.mbt)和[导出格式](../export_test.mbt)分别检查相邻与对角连通、不同分辨率、空锚点、代表帧、CSV 列数和默认隐去缩略图。

## FFmpeg 对照

Windows 实测使用 FFmpeg 9.0.2、Node.js 24.15.0。由 [tools/verify.py](../tools/verify.py) 生成 testsrc2 参考片，320 × 180 像素、25 fps、90 帧。脚本在原始 YUV 数据上独立注入四处编辑，交付片为 91 帧。断言使用预先确定的期望区间。

| 差异 | 参考片帧段 | 交付片帧段 | 交付片起点 |
| --- | --- | --- | --- |
| 缺帧 | [18, 19) | [18, 18) | 720 ms |
| 重复 | [41, 41) | [40, 41) | 1,600 ms |
| 插入 | [55, 55) | [55, 56) | 2,200 ms |
| 局部变化 | [65, 68) | [66, 69) | 2,640 ms |

原始交付片和经 H.264 CRF 18 编解码的交付片都得到上表结果，定位到 12 个变化格，范围为横向 [80, 160)、纵向 [45, 90)。参考片仅经同参数转码时，90 帧全部匹配。静止画面的重复位置存在一次同分选择。90 帧参考索引占 17,312 字节，复用该索引后与直接读取 Y4M 的报告逐字节一致。其他检查覆盖 mono、420、422、444、输出防覆盖、错误输入及自动化退出码。

可在仓库根目录复现。需要 Python 3、启用 libx264 的 FFmpeg 和 Node.js。

```sh
moon check --target all --deny-warn
moon test --target all --deny-warn
moon build --target js --release --deny-warn
python tools/verify.py
python tools/count_core.py
moon package --frozen
```

## 核心代码与可追溯性

[统计脚本](../tools/count_core.py)只计根目录核心库的九个手写 `.mbt` 文件，不计自动生成接口、测试、命令行、示例、运行记录和文档。去掉注释和空行后为 **1,287 行**，进一步去掉仅含符号的行后为 **1,010 行**。

| 文件 | 去空行及注释 | 再去纯符号行 |
| --- | ---: | ---: |
| alignment.mbt | 159 | 128 |
| export.mbt | 119 | 91 |
| format.mbt | 171 | 133 |
| index.mbt | 118 | 93 |
| mapping.mbt | 91 | 70 |
| regions.mbt | 131 | 103 |
| report.mbt | 236 | 189 |
| stream.mbt | 169 | 128 |
| track.mbt | 93 | 75 |

AI 参与了选题检索、MoonBit 实现、测试脚本和说明编写。可通过[公开提交](https://github.com/buildliming/MoonFrameAudit/commits/main/)、[算法说明](algorithm.md)、穷举校验与 FFmpeg 验证检查相关决定。未做大规模真实业务素材评估。合成测试结果不能用来推断任意素材的检出率。
