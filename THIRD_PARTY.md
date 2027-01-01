# 第三方许可与移植说明

鱼饼以 [GNU GPL v3](LICENSE) 发布。应用内随附 GPL-3.0、FFmpeg GPLv2、FFmpeg LGPL 2.1、
AudioStreaming 和 SFBAudioEngine 的 MIT 许可证全文及 BeatNet 模型声明。

## MeloX

移植基于 [MeloX](https://github.com/youshen2/MeloX) 提交
[`0b5ee73`](https://github.com/youshen2/MeloX/tree/0b5ee73a9d0adfc4e35620059c90db033efa0460)，版权归 MeloX 贡献者所有。

| 上游位置 | 鱼饼中的用途和改动 |
| --- | --- |
| `MeloX/Core/Playback/Queue/PlaybackQueue.swift` | 保留乱序、插队与重排，改为本地歌曲队列，并增加移除队列项。 |
| `MeloX/Core/Playback/Session/PlaybackTimelineClock.swift` | 保留平滑播放时钟，由 AudioStreaming 的音频时钟驱动。 |
| `MeloX/Core/Lyrics/` | 保留 LRC、YRC、TTML 解析和逐字同步；增加本地歌词来源、FLAC 标签、偏移、解析限制与文件匹配。 |
| `MeloX/Features/Player/` | 移植播放页、歌词动效、动态背景、均衡器、队列、迷你播放器及 iPad 布局。 |
| `MeloX/Features/Home/`、`Search/`、`Library/` | 首页横向卡片、最近添加、搜索分类、资料库与详情导航改用本地曲库。 |
| `MeloX/Features/FloatingLyrics/` | 画中画歌词、播放控制与设置共用本地歌词时钟。 |
| `MeloXShared/LocalMusic/` | 移植音频副本导入、目录授权、原地播放和歌词读取，增加重扫、隐藏、升级迁移和手动校准。 |
| `MeloX/Core/Playback/AutoMix/` | 保留节拍分析、BeatNet 模型和 AutoMix；改为分析本地音频。 |
| `MeloXDesktop/Core/LocalLibrary/Scanning/LocalLibraryFiles.swift` | 参考目录扫描和路径边界处理。iOS 使用文件协调、文件夹授权和应用内副本。 |

Apple Watch 端直接移植自 [MeloXWatch 3ab37b7](https://github.com/youshen2/MeloX/tree/3ab37b70fd159a54cbf56479831f89bae4bd3e20/MeloXWatch)，包括 App、Root、Player、Playback、Lyrics、Menu、Library、Settings、Models、歌词偏好和本地化资源。账号与在线服务替换为鱼饼手机曲库、离线文件和 WatchConnectivity 遥控。版权归 MeloX 贡献者所有，按 GPL-3.0 发布。

鱼饼不包含 MeloX 的在线音乐服务、EVA、全屏天际歌词 或 TextPV。

## AudioStreaming

播放引擎使用 vendored [AudioStreaming](https://github.com/dimitris-c/AudioStreaming)
1.2.8，原始提交为
[`4d9bb98`](https://github.com/dimitris-c/AudioStreaming/tree/4d9bb98aed4c4a3962fb31d4f7bb44c6696610de)。
其 MIT 许可证位于 `apple/Vendor/AudioStreaming/LICENSE`，改动和合成测试素材见
`apple/Vendor/AudioStreaming/NOTICE.md`。

## SFBAudioEngine

歌曲标签编辑与 DoP 输出使用 [SFBAudioEngine](https://github.com/sbooth/SFBAudioEngine/tree/41196de9db8332562be32f9fec216f1760e09407)。
随包提供 [MIT 许可和版权声明](apple/Resources/SFBAudioEngine-LICENSE.txt)。

## AMSMB2

SMB 共享使用动态链接的 [AMSMB2 4.0.3](https://github.com/amosavian/AMSMB2/tree/1726aaaf7adf63d7d1d2a0c5d1b0e635028215c0)，其中包含 [libsmb2](https://github.com/sahlberg/libsmb2/tree/aff9fa6ba9f41cfd3c15d184554601ec3f6d8d03)。组件按上游 LGPL 2.1 许可分发，许可全文见 `apple/Resources/FFmpeg-LGPL.txt`。

## FFmpeg

离线格式探测和按需转码使用 FFmpeg 8.1.4。构建脚本从 FFmpeg 官方发布站获取源码，
并验证 SHA-256 后为 iOS 和 iOS Simulator 静态构建所需的解码器。构建配置启用了
GPL 解码器。FFmpeg 源码中的 `COPYING.GPLv2` 和 `COPYING.LGPLv2.1` 全文分别随包
提供为 `apple/Resources/FFmpeg-GPLv2.txt` 和 `apple/Resources/FFmpeg-LGPL.txt`。
鱼饼本身依照本仓库的 GPLv3 许可发布。

## BeatNet

AutoMix 使用 BeatNet 的通用模型 Core ML 转换版本。模型以 Creative Commons
Attribution 4.0 International (CC BY 4.0) 授权，归属及转换说明见
`apple/Resources/Models/BeatNet/BeatNet-NOTICE.md`。

在「设置 → 关于」中可查阅随包提供的许可证和模型声明。
