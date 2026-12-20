#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../apple"
sdk=${1:-${PLATFORM_NAME:?}}
arch=arm64
case "$sdk" in
  iphoneos) target=arm64-apple-ios18.0 ;;
  iphonesimulator) arch=$(uname -m); target=$arch-apple-ios18.0-simulator ;;
  *) exit 1 ;;
esac
output="$PWD/.build/audio/$sdk"
version=8.1.4
digest=8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
stamp="$(shasum -a 256 < ../scripts/build-audio.sh | cut -d' ' -f1)-$target-$(xcrun --sdk "$sdk" --show-sdk-version)"
if [[ -f "$output/ready" && "$(cat "$output/ready")" == "$stamp" ]]; then exit 0; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
curl --fail --silent --show-error --location --retry 4 "https://ffmpeg.org/releases/ffmpeg-$version.tar.xz" -o ffmpeg.tar.xz
echo "$digest  ffmpeg.tar.xz" | shasum -a 256 -c -
tar xf ffmpeg.tar.xz
cd "ffmpeg-$version"
sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
flags="-target $target -isysroot $sysroot"
./configure --prefix="$output" --target-os=darwin --arch="$arch" --enable-cross-compile \
  --cc="$(xcrun --sdk "$sdk" -f clang)" --sysroot="$sysroot" --extra-cflags="$flags" --extra-ldflags="$flags" \
  --disable-everything --disable-autodetect --disable-programs --disable-doc --disable-debug --disable-asm \
  --disable-avdevice --disable-avfilter --disable-swscale --disable-network --disable-shared --enable-static \
  --enable-gpl --enable-pic --enable-small --enable-zlib --enable-protocol=file --enable-muxer=flac,ipod --enable-encoder=flac,aac \
  --enable-demuxer=ape,ogg,asf,dsf,iff,wv,tta,mpc,mpc8,tak,au,flac,wav,aiff,caf,mov,aac,mp3,ac3,eac3,dts,matroska \
  --enable-parser=flac,opus,vorbis,aac,mpegaudio,ac3,dca \
  --enable-decoder=ape,vorbis,opus,wmav1,wmav2,wmapro,wmalossless,wmavoice,dsd_lsbf,dsd_msbf,dsd_lsbf_planar,dsd_msbf_planar,dst,wavpack,tta,mpc7,mpc8,tak,flac,alac,aac,mp3,mp2,ac3,eac3,dca,pcm_s8,pcm_u8,pcm_s16be,pcm_s16le,pcm_s24be,pcm_s24le,pcm_s32be,pcm_s32le,pcm_f32be,pcm_f32le,pcm_f64be,pcm_f64le,pcm_mulaw,pcm_alaw \
  || { tail -100 ffbuild/config.log; exit 1; }
make -j"$(sysctl -n hw.ncpu)" install-libs install-headers > "$work/compile.log" || { tail -80 "$work/compile.log"; exit 1; }
echo "$stamp" > "$output/ready"
