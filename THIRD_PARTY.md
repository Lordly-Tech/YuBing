# 第三方许可与移植说明

鱼饼以 [GNU GPL v3](LICENSE) 发布。应用内随附 GPL-3.0 全文、AudioStreaming 的 MIT 许可及 BeatNet 模型声明。

## MeloX

移植基于 [MeloX](https://github.com/youshen2/MeloX) 提交
[`0b5ee73`](https://github.com/youshen2/MeloX/tree/0b5ee73a9d0adfc4e35620059c90db033efa0460)，版权归 MeloX 贡献者所有。

| 上游位置 | 鱼饼中的用途和改动 |
| --- | --- |
| `MeloX/Core/Playback/Queue/PlaybackQueue.swift` | 保留乱序、插队与重排，改为本地歌曲队列，并增加移除队列项。 |
| `MeloX/Core/Playback/Session/PlaybackTimelineClock.swift` | 保留平滑播放时钟，由 AudioStreaming 的音频时钟驱动。 |
| `MeloX/Core/Lyrics/` | 保留 LRC、YRC、TTML 解析和逐字同步；增加本地歌词来源、FLAC 标签、偏移、解析限制与文件匹配。 |
| `MeloX/Features/Player/` | 移植播放页、歌词动效、动态背景、均衡器、队列、迷你播放器及 iPad 布局。 |
| `MeloX/Core/Playback/AutoMix/` | 保留节拍分析、BeatNet 模型和 AutoMix；改为分析本地音频。 |
| `MeloXDesktop/Core/LocalLibrary/Scanning/LocalLibraryFiles.swift` | 参考目录扫描、路径边界和同目录封面查找。iOS 使用文件协调与应用内副本。 |

鱼饼不包含 MeloX 的在线音乐服务、EVA、全屏天际歌词、TextPV 或在线音源。

## AudioStreaming

播放引擎使用 vendored [AudioStreaming](https://github.com/dimitris-c/AudioStreaming)
1.2.8，原始提交为
[`4d9bb98`](https://github.com/dimitris-c/AudioStreaming/tree/4d9bb98aed4c4a3962fb31d4f7bb44c6696610de)。
其 MIT 许可证位于 `apple/Vendor/AudioStreaming/LICENSE`，改动和合成测试素材见
`apple/Vendor/AudioStreaming/NOTICE.md`。

## BeatNet

AutoMix 使用 BeatNet 的通用模型 Core ML 转换版本。模型以 Creative Commons
Attribution 4.0 International (CC BY 4.0) 授权，归属及转换说明见
`apple/Resources/Models/BeatNet/BeatNet-NOTICE.md`。

设置中的开源许可页面展示随包提供的许可证全文。正式构建的「鱼饼源码」链接指向该构建记录的 YuBing 提交。
