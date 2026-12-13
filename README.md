# 鱼饼

鱼饼是基于 [MeloX](https://github.com/youshen2/MeloX) 移植的 iPhone 和 iPad 本地音乐播放器，需要 **iOS / iPadOS 18.0 或更新版本**。歌曲、封面、歌单和歌词保存在本机，可离线播放，无需账号。

## 导入和播放

- 在资料库点「导入音乐」，从「文件」选择歌曲或整个文件夹。导入采用副本，源文件会保留。也可以直接在「文件」把歌曲放进「我的 iPhone / iPad → 鱼饼 → YuBing Library」，然后刷新资料库。
- 播放器使用 AudioStreaming 本地音频引擎，支持 MP3、M4A、AAC、FLAC、WAV、AIFF 和 CAF。APE、DSD、Ogg 等暂未接入额外解码器。升级不删除任何已有音乐文件。
- 曲库按歌曲、专辑、艺人和歌单浏览，可搜索、收藏和加入队列。播放器支持迷你播放条、横竖屏、后台播放、锁屏控制、AirPlay、循环、随机播放、睡眠定时和队列恢复。
- 歌词可读嵌入标签，或同文件夹、同文件名的 LRC、YRC、TTML、TXT 文件。也能在播放页单独导入。同步歌词可点行跳转，有逐字时间的文件会高亮到词。同名的 `.translation.lrc` 与 `.romanization.lrc` 可补充翻译和音译。
- 升级会继续读取原 `Documents/YuBing Library`，并迁移收藏、最近播放与普通歌单。请直接从 TestFlight 更新，以保留本机应用数据。

## 构建与发布

正式包使用 Xcode 27.2、iOS 27.2 SDK 和 18.0 部署目标，应用标识为 `top.lordly.yubing`。打开 `apple/YuBing.xcodeproj`。修改 `apple/project.yml` 或新增源文件后，可使用 `brew install xcodegen` 和 `bash apple/generate-project.sh` 重新生成工程。

`iOS TestFlight` 工作流先在 iOS 18.6 模拟器安装并启动 Release 构建，再验证本地导入、播放、歌词、队列和状态恢复。发布步骤用 Xcode 27.2 归档和签名，检查 IPA 的设备架构、最低版本、签名和开源归属，随后交给 App Store Connect 验证与上传。无需发布时可在手动运行工作流时关闭上传。

## 许可

使用 [GNU GPL v3](LICENSE)。移植源文件、上游版本与改动见[第三方许可](THIRD_PARTY.md)。
