from argparse import ArgumentParser
from pathlib import PurePosixPath
import plistlib
import struct
from zipfile import ZipFile


APP = PurePosixPath("Payload/YuBing.app")
MACHO_MAGIC = {
    bytes.fromhex(magic)
    for magic in ("feedface", "cefaedfe", "feedfacf", "cffaedfe", "cafebabe", "bebafeca", "cafebabf", "bfbafeca")
}
CAMERA_REFERENCES = (
    b"AVCaptureDevice\0",
    b"AVCaptureDeviceInput\0",
    b"AVCapturePhotoOutput\0",
    b"AVCaptureVideoDataOutput\0",
    b"AVCaptureSession\0",
    b"UIImagePickerController\0",
    b"VNDocumentCameraViewController\0",
    b"DataScannerViewController\0",
    b"ff_avfoundation_demuxer",
    b"libavdevice.framework",
)


def verify_main_macho(binary):
    # Xcode's iOS device archive is a single arm64 Mach-O slice.
    if len(binary) < 32 or binary[:4] != bytes.fromhex("cffaedfe"):
        raise SystemExit("Expected a 64-bit little-endian iOS executable.")
    cpu, _, file_type, num_commands, command_bytes = struct.unpack_from("<5I", binary, 4)
    if cpu != 0x0100000C or file_type != 2 or command_bytes > len(binary) - 32:
        raise SystemExit("Expected an arm64 device executable.")
    offset = 32
    for _ in range(num_commands):
        if offset + 8 > len(binary):
            break
        command, size = struct.unpack_from("<II", binary, offset)
        if size < 8 or offset + size > 32 + command_bytes:
            break
        if command == 0x32 and size >= 24:
            platform, minimum, sdk = struct.unpack_from("<3I", binary, offset + 8)
            if platform != 2 or minimum != (18 << 16) or sdk >> 8 != ((27 << 8) | 2):
                raise SystemExit(f"Wrong device platform, Mach-O deployment target or SDK: {platform}, {minimum:x}, {sdk:x}.")
            return
        offset += size
    raise SystemExit("Mach-O slice has no iOS build version command.")


def verify_ipa(path, revision=None):
    with ZipFile(path) as ipa:
        info = plistlib.loads(ipa.read(str(APP / "Info.plist")))
        sdk = info.get("DTSDKName", "")
        if sdk != "iphoneos27.2":
            raise SystemExit(f"Expected the iOS 27.2 SDK, found {sdk!r}.")
        minimum = info.get("MinimumOSVersion", "")
        if minimum not in ("18.0", "18.0.0"):
            raise SystemExit(f"Expected minimum iOS 18.0, found {minimum!r}.")
        if info.get("CFBundleIdentifier") != "top.lordly.yubing" or set(info.get("UIDeviceFamily", [])) != {1, 2}:
            raise SystemExit("The exported archive does not target both iPhone and iPad with the existing app ID.")
        if revision and info.get("YuBingSourceRevision") != revision:
            raise SystemExit("The IPA does not identify the exact public source revision.")
        for name in ("GPL-3.0.txt", "ThirdPartyNotices.md", "AudioStreaming-LICENSE.txt", "BeatNet-NOTICE.md"):
            if str(APP / name) not in ipa.namelist() or not ipa.getinfo(str(APP / name)).file_size:
                raise SystemExit(f"The release archive is missing {name}.")
        model = str(APP / "BeatNetBDA.mlmodelc") + "/"
        if not any(entry.filename.startswith(model) and entry.file_size for entry in ipa.infolist()):
            raise SystemExit("The release archive is missing the compiled BeatNet model.")
        if "audio" not in info.get("UIBackgroundModes", []):
            raise SystemExit("The exported app is missing background audio support.")
        if "NSCameraUsageDescription" in info:
            raise SystemExit("The exported app still declares a camera purpose string.")

        main_binary = str(APP / info["CFBundleExecutable"])
        found_main_binary = False
        for member in ipa.infolist():
            if member.is_dir() or not PurePosixPath(member.filename).is_relative_to(APP):
                continue
            if any(part.endswith((".appex", ".app")) for part in PurePosixPath(member.filename).relative_to(APP).parts):
                raise SystemExit(f"Unexpected nested application or extension in {member.filename}.")
            if any(part.startswith("libavdevice.") for part in PurePosixPath(member.filename).parts):
                raise SystemExit(f"Unexpected FFmpeg device capture dependency in {member.filename}.")
            with ipa.open(member) as stream:
                magic = stream.read(4)
                if magic not in MACHO_MAGIC:
                    continue
                binary = magic + stream.read()
                if member.filename == main_binary:
                    found_main_binary = True
                    verify_main_macho(binary)
            for marker in CAMERA_REFERENCES:
                if marker in binary:
                    raise SystemExit(f"Camera reference {marker.rstrip(bytes(1)).decode()} in {member.filename}.")
        if not found_main_binary:
            raise SystemExit(f"Main Mach-O executable not found at {main_binary}.")
        version = info["CFBundleShortVersionString"]
        build = info["CFBundleVersion"]
        print(f"Verified YuBing {version} ({build}), {sdk}, minimum iOS {minimum}, background audio, and no known camera references.")


if __name__ == "__main__":
    parser = ArgumentParser(description="Verify release properties of the exported YuBing IPA.")
    parser.add_argument("ipa")
    parser.add_argument("--revision")
    args = parser.parse_args()
    verify_ipa(args.ipa, args.revision)
