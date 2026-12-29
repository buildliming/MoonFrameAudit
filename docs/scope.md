# 选题记录 · 2026-12-26

## 要解决的问题

同一段视频经过剪辑、转码或渲染后，可能少帧、多帧，甚至总帧数相同但中间一段错位。目标是从两组亮度帧重建保序对应关系，给出两侧各自的时间段及局部差异位置。核验对象是解码后的画面。容器结构、字幕、音频和色度不在首版范围内。

## 与已有项目的关系

以上为 0.1.0 的初始范围。0.2.0 在双片核验基础上加入原始色度平面的逐像素对照和基于画面对应表的字幕迁移。音频、压缩视频解码和剪辑工程管理仍由上游工具负责。

在 [Mooncakes 模块索引](https://mooncakes.io/api/v0/modules) 当日返回的 4,828 条模块记录中，按名称、关键词、简介及仓库字段筛选 video、YUV、Y4M、FFmpeg、frame alignment、frame diff、temporal alignment、SSIM、视频、丢帧、重帧、逐帧、时序对齐等词，再对照邻近模块的公开说明。也核对了作者的 GitHub 仓库与此前项目申报书。

| 相关工作 | 主要用途 | 本项目的分工 |
| --- | --- | --- |
| [shunge/image](https://mooncakes.io/docs/shunge/image)、[moonvision](https://github.com/buildliming/moonvision)、[MoonMaskTrace](https://github.com/buildliming/MoonMaskTrace) | 图片解码、标注增强和几何采样、掩码矢量化 | 只接收解码结果，处理两条时间序列 |
| [mooncv](https://mooncakes.io/docs/moonbitstack/mooncv)、[pixelmatch](https://mooncakes.io/docs/sgy1023-crt/pixelmatch) | 视觉算法、光流、单对图像的质量与像素差异 | 先推断跨帧对应关系，局部差异仅在配对后计算 |
| [moonmedia](https://mooncakes.io/docs/moonbitstack/moonmedia)、[ffmpeg-moonbit](https://mooncakes.io/docs/milkbobo/ffmpeg-moonbit) | 流媒体、封装、编解码 | 只读取解码后亮度平面或未压缩 Y4M |
| [moontimeline](https://mooncakes.io/docs/white-bear233/moontimeline)、[moonpost](https://mooncakes.io/docs/MaoDingA/moonpost) | 剪辑时间线、字幕和交付清单 | 从画面内容推断编辑差异，无需剪辑工程或字幕 |

筛选范围内未发现将双片保序对齐、额外重复帧分类、两侧帧段和画面变化区域一起提供的同定位模块。索引会更新，元数据也可能省略部分功能，以上结论限于本次检索。

## 设计依据

- [YUV4MPEG2 手册](https://manpages.debian.org/bookworm/mjpegtools/yuv4mpeg.5.en.html)与[格式说明](https://wiki.multimedia.cx/index.php/YUV4MPEG2)用于核对流头、帧头、像素平面与扩展字段。
- 序列比对采取有带宽限制的全局动态规划。成本、回溯规则和差异聚合均由本项目独立实现。没有移植其他项目源码。
- [十二月赛公开说明](https://moonbitlang.github.io/Hackathon2026/)列出了开源仓库、可复现示例、测试和开发记录等验收要点。
