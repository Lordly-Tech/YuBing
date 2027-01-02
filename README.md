# 鱼饼 · YuBing

[![GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE) [![iOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-red)](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005) [![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-black)](https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005)

<p align="center">为 iPhone、iPad 和 Apple Watch 设计的本地音乐播放器。</p>

<p align="center">
  <a href="https://yubing.lordly.top/"><img src="https://img.shields.io/badge/鱼饼-访问官网-c8a84b?style=flat-square" /></a>&nbsp;
  <a href="https://apps.apple.com/cn/app/%E9%B1%BC%E9%A5%BC/id6791988005"><img src="https://img.shields.io/badge/App_Store-获取-0D96F6?style=flat-square&logo=apple&logoColor=white" /></a>
</p>

<p align="center">
  <a href="https://qm.qq.com/q/SaStsg7gyW"><img src="https://img.shields.io/badge/QQ_交流群-加入群组-1d7afc?style=flat-square&logo=qq&logoColor=white" /></a>
</p>

> 鱼饼是独立开发的本地音乐播放器，不提供音乐资源，与任何音乐平台不存在合作或授权关系。请仅导入、播放和传输你有权使用的内容。本项目依照 GPL-3.0 提供，不附带任何保证，使用风险由用户自行承担。

## 免责声明

鱼饼不提供音乐、歌词或封面资源。歌曲、歌词、专辑封面及商标归各自权利人所有，请仅导入和播放你有权使用的内容。连接第三方服务时，请遵守该服务的使用条款。

本项目依照 GNU GPL-3.0 开源，按"现状"提供，不附带任何明示或暗示的保证。因使用本项目产生的风险由用户自行承担。

<p align="center">
  <img src="website/assets/shelf.webp" width="19%" alt="专辑架" />
  <img src="website/assets/player.webp" width="19%" alt="正在播放" />
  <img src="website/assets/lyrics.webp" width="19%" alt="歌词" />
  <img src="website/assets/library.webp" width="19%" alt="音乐库" />
  <img src="website/assets/album.webp" width="19%" alt="专辑" />
</p>

## 功能

**播放**
- Cover Flow 专辑架，iPhone 单排、iPad 双排，横竖屏均可
- 支持 20+ 格式：MP3、AAC、FLAC、ALAC、WAV、AIFF、APE、DSD、Ogg、Opus、WMA 等
- 播放页显示格式 / 采样率 / 位深，Hi-Res 金色标注
- 兼容 USB DAC 的 DoP 直通
- 十段 EQ 均衡器

**歌词**
- LRC 逐行、LRC 逐字、增强型 LRC（ESLyric）、YRC、TTML、SRT、ASS 与内嵌歌词
- 识别真实逐字时间标记后才启用逐字辉光，不对普通歌词做等分占位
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
