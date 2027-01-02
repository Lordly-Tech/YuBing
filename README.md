# 鱼饼 · YuBing

[![GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE) [![iOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-black)](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005) [![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-black)](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005)

为 iPhone、iPad 和 Apple Watch 设计的本地音乐播放器。

[官网](https://yubing.lordly.top/) · [App Store](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005) · [QQ 交流群](https://qm.qq.com/q/SaStsg7gyW) · [隐私政策](https://yubing.lordly.top/privacy.html)

![](website/assets/record.webp)

## 功能

**播放**
- Cover Flow 专辑架，iPhone 单排、iPad 双排，横竖屏均可
- 支持 20+ 格式：MP3、AAC、FLAC、ALAC、WAV、AIFF、APE、DSD、Ogg、Opus、WMA 等
- 播放页显示格式 / 采样率 / 位深，Hi-Res 金色标注
- 兼容 USB DAC 的 DoP 直通
- 十段 EQ 均衡器

**歌词**
- LRC、YRC、TTML、内嵌标签同步显示
- 双语（翻译 + 音译），逐句高亮
- 歌词画中画
- 按歌曲保存时间偏移

**传输与服务**
- Wi-Fi 传输，局域网扫码导入
- SMB、WebDAV、Navidrome、飞牛音乐 / 云盘
- Apple Watch 离线同步，脱机独立播放
- 传输进度及历史记录

**Apple Watch**
- 浏览本地曲库、专辑、艺人、歌单、收藏
- 播放时同步逐句歌词，点击跳转
- 数码表冠调节音量
- 从 iPhone 最近播放导入，无需手机独立播放

## 下载

[App Store](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005) — iOS / iPadOS 18.0+，watchOS 11.0+

免费版导入上限 10 首，Pro 一次购买解除限制，同一 Apple ID 可恢复，配对的 Watch 无需单独购买。

## 构建

需要 Xcode 27.2、iOS 27.2 SDK，部署目标 iOS 18.0，Bundle ID `top.lordly.yubing`。

修改 `apple/project.yml` 或新增源文件后重新生成工程：

```bash
brew install xcodegen
bash apple/generate-project.sh
```

GitHub Actions `iOS TestFlight` 工作流负责归档和上传，不运行模拟器。

## 许可

[GNU GPL v3](LICENSE)。移植来源、上游版本与改动见 [THIRD_PARTY.md](THIRD_PARTY.md)。
