# Third-Party Notices

## MeloX

YuBing's local album detail structure, playback queue, mini-player, portrait and landscape now-playing interfaces, synchronized lyric timeline, staggered focus movement, and per-character glow/lift rendering are adapted from MeloX.

- Source project: https://github.com/youshen2/MeloX
- License: GNU General Public License version 3
- License text included at the repository root and at: `MeloX-GPL-3.0.txt`

The adapted code was changed to support YuBing's local `LibraryItem` library, embedded and sidecar lyrics, macOS, and watchOS.

MeloX's upstream acknowledgements are preserved for BetterLyrics, Lyricify-Lyrics-Helper, and YesPlayMusic. Those projects remain governed by their respective licenses.

## FFmpeg

YuBing links the FFmpeg 7.1.3 audio and container libraries distributed by
[ffmpeg-libav-spm](https://github.com/tylerjonesio/ffmpeg-libav-spm) in release
`min.v7.1.3.0`. The local integration at `apple/Packages/FFmpegLibav` is based
on upstream revision `70acff8279dc8a8e87cce5eb53fc52104aa47703` and excludes the
device capture library. The upstream package license is retained in that directory.
FFmpeg source is available from [FFmpeg](https://ffmpeg.org/download.html).
