# 第三方许可

鱼饼以 [GNU GPL v3](LICENSE) 发布。以下实现来自 [MeloX](https://github.com/youshen2/MeloX)，原版权归 MeloX 贡献者所有。移植以 [0b5ee73](https://github.com/youshen2/MeloX/tree/0b5ee73a9d0adfc4e35620059c90db033efa0460) 为基准。

| 上游位置 | 鱼饼中的用途和改动 |
| --- | --- |
| `MeloX/Core/Playback/Queue/PlaybackQueue.swift` | 改用本地歌曲，保留乱序、插队和重排，增加移除队列项。 |
| `MeloX/Core/Playback/Session/PlaybackTimelineClock.swift` | 平滑播放时钟由本地 AVPlayer 驱动。 |
| `MeloX/Core/Lyrics/` | 保留 LRC、YRC、TTML 解析与同步歌词时间线，增加本地歌词读取、偏移、解析限制和文件匹配。 |
| `MeloX/Features/Player/NowPlaying/` 与 `MiniPlayer/` | 移植传输按钮、动态背景的运动算法、横竖屏播放布局及迷你播放器交互。 |
| `MeloXDesktop/Core/LocalLibrary/Scanning/LocalLibraryFiles.swift` | 参考目录扫描、路径边界与同目录封面查找。iOS 使用文件提供方协调和应用内副本。 |

应用不含 MeloX 的在线服务、EVA、天际、文字 PV、模型、音源或原项目品牌素材。应用内附 GPL 全文和归属说明，设置页提供当前发布对应的源代码链接。
