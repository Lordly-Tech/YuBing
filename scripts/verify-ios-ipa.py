from argparse import ArgumentParser
from pathlib import PurePosixPath
import plistlib
import struct
from zipfile import ZipFile


APP = PurePosixPath("Payload/YuBing.app")
MUSIC_BONJOUR_TYPES = {
    "_smb._tcp", "_webdav._tcp", "_webdavs._tcp", "_http._tcp", "_https._tcp",
    "_navidrome._tcp", "_subsonic._tcp",
}


def verify_music_discovery(info):
    if not (info.get("NSLocalNetworkUsageDescription") or "").strip():
        raise SystemExit("Missing purpose string for local network access.")
    missing = MUSIC_BONJOUR_TYPES.difference(info.get("NSBonjourServices", []))
    if missing:
        raise SystemExit(f"Missing Bonjour service types: {', '.join(sorted(missing))}.")


# LC_LOAD_DYLIB, LC_REEXPORT_DYLIB, LC_LOAD_UPWARD_DYLIB. Weak links are optional.
REQUIRED_DYLIB_COMMANDS = {0xC, 0x8000001F, 0x80000023}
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


def macho_slices(binary):
    magic = binary[:4]
    if magic in (bytes.fromhex("cafebabe"), bytes.fromhex("bebafeca"),
                 bytes.fromhex("cafebabf"), bytes.fromhex("bfbafeca")):
        little_endian = magic in (bytes.fromhex("bebafeca"), bytes.fromhex("bfbafeca"))
        endian = "<" if little_endian else ">"
        is_64 = magic in (bytes.fromhex("cafebabf"), bytes.fromhex("bfbafeca"))
        count = struct.unpack_from(endian + "I", binary, 4)[0]
        entry_format = endian + ("IIQQII" if is_64 else "IIIII")
        entry_size = struct.calcsize(entry_format)
        if count < 1 or 8 + count * entry_size > len(binary):
            raise SystemExit("Invalid universal Mach-O architecture table.")
        slices = []
        for index in range(count):
            entry = struct.unpack_from(entry_format, binary, 8 + index * entry_size)
            cpu, offset, size = entry[0], entry[2], entry[3]
            if offset > len(binary) or size > len(binary) - offset:
                raise SystemExit("Universal Mach-O slice is out of bounds.")
            slices.append((cpu, binary[offset:offset + size]))
        return slices

    if magic in (bytes.fromhex("cffaedfe"), bytes.fromhex("cefaedfe")):
        endian = "<"
    elif magic in (bytes.fromhex("feedfacf"), bytes.fromhex("feedface")):
        endian = ">"
    else:
        raise SystemExit("Expected a device Mach-O executable.")
    is_64 = magic in (bytes.fromhex("cffaedfe"), bytes.fromhex("feedfacf"))
    header_size = 32 if is_64 else 28
    if len(binary) < header_size:
        raise SystemExit("Mach-O header is truncated.")
    cpu = struct.unpack_from(endian + "I", binary, 4)[0]
    _, file_type, num_commands, command_bytes = struct.unpack_from(
        endian + "4I", binary, 8
    )
    if file_type not in (2, 6) or command_bytes > len(binary) - header_size:
        raise SystemExit("Expected a valid device Mach-O executable.")
    return [(cpu, binary)]


def required_framework(command, endian):
    if len(command) < 24:
        raise SystemExit("Truncated Mach-O dylib command.")
    start = struct.unpack_from(endian + "I", command, 8)[0]
    end = command.find(b"\0", start)
    if start < 24 or end < 0:
        raise SystemExit("Invalid Mach-O dylib name.")
    name = command[start:end].decode("utf-8")
    for prefix in ("@rpath/", "@executable_path/Frameworks/"):
        if name.startswith(prefix) and ".framework/" in name:
            return name[len(prefix):]
    return None


def verify_device_macho(
    binary, label, platform, minimum, sdk, allowed_cpus,
    minimum_by_cpu=None, required_cpus=None, framework=False,
):
    slices = macho_slices(binary)
    if not slices:
        raise SystemExit(f"{label} executable has no architecture slices.")
    found_cpus = set()
    dependencies = set()
    for cpu, thin in slices:
        found_cpus.add(cpu)
        magic = thin[:4]
        endian = "<" if magic in (
            bytes.fromhex("cffaedfe"), bytes.fromhex("cefaedfe")
        ) else ">"
        is_64 = magic in (bytes.fromhex("cffaedfe"), bytes.fromhex("feedfacf"))
        header_size = 32 if is_64 else 28
        if len(thin) < header_size:
            raise SystemExit(f"{label} Mach-O header is truncated.")
        _, _, file_type, num_commands, command_bytes = struct.unpack_from(
            endian + "5I", thin, 4
        )
        actual_cpu = struct.unpack_from(endian + "I", thin, 4)[0]
        if (cpu != actual_cpu or cpu not in allowed_cpus or file_type != (6 if framework else 2)
                or command_bytes > len(thin) - header_size):
            raise SystemExit(f"Unexpected {label} device architecture or executable type.")
        offset = header_size
        found_build_version = False
        for _ in range(num_commands):
            if offset + 8 > header_size + command_bytes:
                raise SystemExit(f"Truncated load commands in {label} executable.")
            command, size = struct.unpack_from(endian + "II", thin, offset)
            if size < 8 or offset + size > header_size + command_bytes:
                raise SystemExit(f"Invalid load command in {label} executable.")
            if command in REQUIRED_DYLIB_COMMANDS:
                name = required_framework(thin[offset:offset + size], endian)
                if name:
                    dependencies.add((name, cpu))
            if command == 0x32 and size >= 24:
                actual_platform, actual_minimum, actual_sdk = struct.unpack_from(
                    endian + "3I", thin, offset + 8
                )
                expected_minimum = (
                    minimum_by_cpu.get(cpu, minimum)
                    if minimum_by_cpu is not None else minimum
                )
                # Prebuilt frameworks can use older SDKs and deployment targets.
                if framework:
                    compatible = actual_minimum <= expected_minimum
                else:
                    compatible = actual_minimum == expected_minimum and actual_sdk >> 8 == sdk
                if actual_platform != platform or not compatible:
                    raise SystemExit(
                        f"Wrong {label} platform, deployment target or SDK: "
                        f"CPU {cpu:x}, platform {actual_platform}, "
                        f"minimum {actual_minimum:x} (expected {expected_minimum:x}), "
                        f"SDK {actual_sdk:x}."
                    )
                found_build_version = True
            offset += size
        if not found_build_version and not framework:
            raise SystemExit(f"{label} Mach-O slice has no build version command.")
    if required_cpus is not None and not required_cpus.issubset(found_cpus):
        missing = ", ".join(f"{cpu:x}" for cpu in sorted(required_cpus - found_cpus))
        raise SystemExit(f"{label} executable is missing required CPU slices: {missing}.")
    return dependencies, found_cpus


def verify_main_macho(binary, framework_name=None):
    return verify_device_macho(
        binary, framework_name or "iOS", 2, 18 << 16, (27 << 8) | 2, {0x0100000C},
        framework=framework_name is not None,
    )


def verify_watch_macho(binary, framework_name=None):
    return verify_device_macho(
        binary, framework_name or "watchOS", 4, 11 << 16, (27 << 8) | 2,
        {0x0100000C, 0x0200000C},
        minimum_by_cpu={
            # arm64_32 is used by watches running watchOS 11 through 25.
            0x0200000C: 11 << 16,
            # The arm64 watch architecture was introduced with watchOS 26.
            0x0100000C: 26 << 16,
        },
        required_cpus=None if framework_name else {0x0200000C},
        framework=framework_name is not None,
    )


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
        if info.get("NSHumanReadableCopyright") != "© 2027 Lordly Tech":
            raise SystemExit("The app is missing the release copyright notice.")
        for name in (
            "GPL-3.0.txt", "FFmpeg-GPLv2.txt", "FFmpeg-LGPL.txt",
            "ThirdPartyNotices.md", "AudioStreaming-LICENSE.txt",
            "SFBAudioEngine-LICENSE.txt", "BeatNet-NOTICE.md",
        ):
            if str(APP / name) not in ipa.namelist() or not ipa.getinfo(str(APP / name)).file_size:
                raise SystemExit(f"The release archive is missing {name}.")
        model = str(APP / "BeatNetBDA.mlmodelc") + "/"
        if not any(entry.filename.startswith(model) and entry.file_size for entry in ipa.infolist()):
            raise SystemExit("The release archive is missing the compiled BeatNet model.")
        if "audio" not in info.get("UIBackgroundModes", []):
            raise SystemExit("The exported app is missing background audio support.")
        verify_music_discovery(info)
        if "NSCameraUsageDescription" in info:
            raise SystemExit("The exported app still declares a camera purpose string.")

        main_binary = str(APP / info["CFBundleExecutable"])
        found_main_binary = False
        required = set()
        embedded = set()
        watch_apps = {}
        found_watch_binaries = set()
        for member in ipa.infolist():
            if member.is_dir() or not PurePosixPath(member.filename).is_relative_to(APP):
                continue
            relative = PurePosixPath(member.filename).relative_to(APP)
            if relative.suffix.lower() == ".storekit" or "StoreKitTest.framework" in relative.parts:
                raise SystemExit(f"StoreKit test resource in the release app: {member.filename}.")
            app_parts = [part for part in relative.parts if part.endswith(".app")]
            if any(part.endswith(".appex") for part in relative.parts):
                raise SystemExit(f"Unexpected app extension in {member.filename}.")
            if app_parts:
                if len(app_parts) != 1 or len(relative.parts) < 3 or relative.parts[0] != "Watch":
                    raise SystemExit(f"Unexpected nested application in {member.filename}.")
                watch_path = APP / "Watch" / app_parts[0]
                watch_info_path = watch_path / "Info.plist"
                if str(watch_path) not in watch_apps:
                    watch_apps[str(watch_path)] = plistlib.loads(
                        ipa.read(str(watch_info_path))
                    )
                watch_info = watch_apps[str(watch_path)]
                if watch_info.get("CFBundleIdentifier") != "top.lordly.yubing.watchkitapp":
                    raise SystemExit("The embedded watch app has an unexpected bundle ID.")
                if watch_info.get("WKCompanionAppBundleIdentifier") != "top.lordly.yubing":
                    raise SystemExit("The embedded watch app points to a different iPhone app.")
                if watch_info.get("NSHumanReadableCopyright") != info["NSHumanReadableCopyright"]:
                    raise SystemExit("The iPhone and watch app copyright notices do not match.")
                if watch_info.get("MinimumOSVersion") not in ("11.0", "11.0.0"):
                    raise SystemExit("The embedded watch app does not support watchOS 11.")
                if "audio" not in watch_info.get("UIBackgroundModes", []):
                    raise SystemExit("The embedded watch app is missing background audio support.")
                if watch_info.get("WKRunsIndependentlyOfCompanionApp") not in (True, "YES", "true"):
                    raise SystemExit("The embedded watch app is not configured to run independently.")
                if watch_info.get("DTSDKName") != "watchos27.2" or set(watch_info.get("UIDeviceFamily", [])) != {4}:
                    raise SystemExit("The embedded watch app was not built for watchOS 27.2 devices.")
                if info["CFBundleShortVersionString"] != watch_info.get("CFBundleShortVersionString"):
                    raise SystemExit("The iPhone and watch app versions do not match.")
                if info["CFBundleVersion"] != watch_info.get("CFBundleVersion"):
                    raise SystemExit("The iPhone and watch app build numbers do not match.")
            if any(part.startswith("libavdevice.") for part in relative.parts):
                raise SystemExit(f"Unexpected FFmpeg device capture dependency in {member.filename}.")
            with ipa.open(member) as stream:
                magic = stream.read(4)
                if magic not in MACHO_MAGIC:
                    continue
                binary = magic + stream.read()
                if b"StoreKitTest.framework/StoreKitTest" in binary:
                    raise SystemExit(f"StoreKitTest linked from release binary {member.filename}.")
                dependencies = set()
                owner = watch_path if app_parts else APP
                if member.filename == main_binary:
                    found_main_binary = True
                    dependencies, _ = verify_main_macho(binary)
                elif app_parts and member.filename == str(watch_path / watch_info["CFBundleExecutable"]):
                    found_watch_binaries.add(str(watch_path))
                    dependencies, _ = verify_watch_macho(binary)
                elif (PurePosixPath(member.filename).parent.parent == owner / "Frameworks"
                      and relative.parent.suffix == ".framework"):
                    verify_framework = verify_watch_macho if app_parts else verify_main_macho
                    dependencies, cpus = verify_framework(binary, member.filename)
                    embedded.update((PurePosixPath(member.filename), cpu) for cpu in cpus)
                required.update((owner / "Frameworks" / name, cpu) for name, cpu in dependencies)
                for marker in CAMERA_REFERENCES:
                    if marker in binary:
                        raise SystemExit(
                            f"Camera reference {marker.rstrip(bytes(1)).decode()} "
                            f"in {member.filename}."
                        )
        if not found_main_binary:
            raise SystemExit(f"Main Mach-O executable not found at {main_binary}.")
        if len(watch_apps) != 1:
            raise SystemExit(f"Expected one embedded Apple Watch app, found {len(watch_apps)}.")
        if set(watch_apps) != found_watch_binaries:
            raise SystemExit("The embedded Apple Watch app executable is missing or invalid.")
        if required - embedded:
            missing = ", ".join(f"{name} (CPU {cpu:x})" for name, cpu in sorted(required - embedded))
            raise SystemExit(f"Missing required dynamic framework binaries: {missing}.")
        print(f"Verified {len(required)} required dynamic framework slices.")
        version = info["CFBundleShortVersionString"]
        build = info["CFBundleVersion"]
        print(f"Verified YuBing {version} ({build}), {sdk}, minimum iOS {minimum}, background audio, and no known camera references.")


if __name__ == "__main__":
    parser = ArgumentParser(description="Verify release properties of the exported YuBing IPA.")
    parser.add_argument("ipa")
    parser.add_argument("--revision")
    args = parser.parse_args()
    verify_ipa(args.ipa, args.revision)
