<h1 align="center">鱼饼 YuBing</h1>

<p align="center">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-GPLv3-blue.svg" alt="License: GPL v3">
  </a>
  <a href="#运行环境">
    <img src="https://img.shields.io/badge/platforms-iPhone%20%7C%20iPad%20%7C%20Mac%20%7C%20Apple%20Watch-black.svg" alt="Apple platforms">
  </a>
</p>

<p align="center">为 iPhone、iPad、Mac 和 Apple Watch 打造的本地音乐播放器。</p>

<p align="center">
  <img width="256" height="256" alt="鱼饼icon" src="https://github.com/user-attachments/assets/7b00c976-40f0-4bad-a4db-0b8cc4ba5f7f">
</p>

## 功能

- 本地曲库提供歌曲、专辑、艺人、收藏和自建歌单，可按歌曲名、艺人或专辑搜索。
- 从「文件」导入音频和歌词，读取封面、艺人、专辑和音质信息。无需注册账号。
- 迷你播放器、横屏播放器、后台播放、锁屏和耳机控制、AirPlay、倍速与睡眠定时。
- 查看接下来播放的实际顺序，将歌曲排到下一首、加入队尾、调整顺序或移除。支持随机、循环和播放状态恢复。
- 普通同步歌词支持 LRC、YRC、内嵌歌词和翻译歌词。可点按歌词跳转，播放控件始终可用。未包含 EVA 样式和全屏天际歌词。
- 可将歌曲从 iPhone 传到已配对的 Apple Watch，之后在手表上离线播放。系统会在后台排队传输。

## 导入音乐

在曲库点击「导入」，可多选 MP3、M4A、AAC、WAV、AIFF、CAF、FLAC、ALAC、DSD、DSF、DFF、APE、OGG、Opus 和 WMA。部分格式需要在本机转码后才能播放，受 DRM 保护的文件无法播放。

音频和同名歌词可以一次导入。例如：

```text
Song.flac
Song.lrc
Song.yrc
Song.tlrc
Song.tyrc
```

升级后，旧版已导入的音乐和歌单会沿用原有资料库。旧版文件、阅读和图库入口已移除，升级时不会删除旧文件。在 iPhone 和 iPad 上，可以在「文件」应用的鱼饼目录查看这些文件。

## 运行环境

- iPhone 和 iPad 需要 iOS 或 iPadOS 18.0 及以上。
- Mac 需要 macOS 15 及以上，Apple Watch 需要 watchOS 10 及以上。

## 构建

使用 Xcode 26 或更高版本打开 `apple/YuBing.xcodeproj`，为相应的 `YuBing`、`YuBingMac` 和 `YuBingWatch` 目标选择开发团队。如需修改 Bundle Identifier，Watch 标识必须使用手机标识作前缀。工程定义在 `apple/project.yml` 中维护。

iOS TestFlight 工作流先在 iOS 18.6 模拟器上检查安装和启动，再使用 Xcode 27 构建 iPhone、iPad 和配对的 Apple Watch 版本。macOS 工作流支持无需签名的编译验证。

## 致谢与许可证

专辑页、播放队列、迷你播放器和同步歌词由 [MeloX](https://github.com/youshen2/MeloX) 的相关实现适配而来。详细说明见 [`ThirdPartyNotices.md`](apple/Resources/ThirdPartyNotices.md)。

鱼饼以 [GNU General Public License version 3](LICENSE) 发布。MeloX 上游对 BetterLyrics、Lyricify-Lyrics-Helper 和 YesPlayMusic 的致谢一并保留。
