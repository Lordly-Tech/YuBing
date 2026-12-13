from argparse import ArgumentParser
from pathlib import PurePosixPath
import plistlib
import re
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


def verify_ipa(path):
    with ZipFile(path) as ipa:
        info = plistlib.loads(ipa.read(str(APP / "Info.plist")))
        sdk = info.get("DTSDKName", "")
        match = re.fullmatch(r"iphoneos(\d+)(?:\.\d+)*", sdk)
        if not match or int(match[1]) < 27:
            raise SystemExit(f"Expected the iOS 27 SDK or newer, found {sdk!r}.")
        minimum = info.get("MinimumOSVersion", "")
        if minimum not in ("18.0", "18.0.0"):
            raise SystemExit(f"Expected minimum iOS 18.0, found {minimum!r}.")
        if "audio" not in info.get("UIBackgroundModes", []):
            raise SystemExit("The exported app is missing background audio support.")
        if "NSCameraUsageDescription" in info:
            raise SystemExit("The exported app still declares a camera purpose string.")

        main_binary = str(APP / info["CFBundleExecutable"])
        found_main_binary = False
        for member in ipa.infolist():
            if member.is_dir() or not PurePosixPath(member.filename).is_relative_to(APP):
                continue
            if any(part.startswith("libavdevice.") for part in PurePosixPath(member.filename).parts):
                raise SystemExit(f"Unexpected FFmpeg device capture dependency in {member.filename}.")
            with ipa.open(member) as stream:
                if stream.read(4) not in MACHO_MAGIC:
                    continue
                found_main_binary |= member.filename == main_binary
                binary = stream.read()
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
    verify_ipa(parser.parse_args().ipa)
