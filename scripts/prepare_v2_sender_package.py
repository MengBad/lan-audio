#!/usr/bin/env python3
"""Validate v2 release metadata and generate a platform-specific Tauri CI overlay."""

import argparse
import json
import re
import struct
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TAURI = ROOT / "apps" / "desktop" / "src-tauri"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
PACKAGES = (
    "lan_audio_desktop",
    "lan_audio_domain",
    "lan_audio_protocol",
    "lan_audio_server",
)


def validate_version(root):
    version = (root / "VERSION").read_text(encoding="ascii").strip()
    if not re.fullmatch(r"2\.(0|[1-9]\d*)\.(0|[1-9]\d*)", version):
        raise ValueError(f"packaging requires an exact v2 MAJOR.MINOR.PATCH, got {version!r}")
    root_manifest = tomllib.loads((root / "Cargo.toml").read_text(encoding="utf-8-sig"))
    workspace_version = root_manifest["workspace"]["package"]["version"]
    desktop = root / "apps" / "desktop" / "src-tauri"
    desktop_manifest = tomllib.loads((desktop / "Cargo.toml").read_text(encoding="utf-8-sig"))
    desktop_version = desktop_manifest["package"]["version"]
    if desktop_version == {"workspace": True}:
        desktop_version = workspace_version
    tauri = json.loads((desktop / "tauri.conf.json").read_text(encoding="utf-8-sig"))
    check = {
        "Cargo workspace": workspace_version,
        "desktop Cargo": desktop_version,
        "Tauri": tauri["version"],
    }
    lock = tomllib.loads((root / "Cargo.lock").read_text(encoding="utf-8-sig"))
    for name in PACKAGES:
        entries = [pkg["version"] for pkg in lock["package"]
                   if pkg["name"] == name and "source" not in pkg]
        check[f"Cargo.lock {name}"] = entries[0] if len(entries) == 1 else None
    mismatch = [f"{name}={value!r}" for name, value in check.items() if value != version]
    if mismatch:
        raise ValueError(f"VERSION={version!r} but " + ", ".join(mismatch))
    return version


def largest_square_png(ico):
    if len(ico) < 6:
        raise ValueError("truncated ICO")
    reserved, file_type, count = struct.unpack_from("<HHH", ico)
    directory_end = 6 + 16 * count
    if (reserved, file_type) != (0, 1) or directory_end > len(ico):
        raise ValueError("invalid ICO directory")
    images = []
    for index in range(count):
        width, height, _, _, _, _, size, offset = struct.unpack_from(
            "<BBBBHHII", ico, 6 + 16 * index
        )
        size_pixels = width or 256
        if size_pixels != (height or 256) or offset < directory_end or offset + size > len(ico):
            continue
        payload = ico[offset:offset + size]
        if len(payload) >= 24 and payload.startswith(PNG_MAGIC) and payload[12:16] == b"IHDR":
            if struct.unpack_from(">II", payload, 16) == (size_pixels, size_pixels):
                images.append((size_pixels, payload))
    if not images:
        raise ValueError("ICO contains no square PNG source")
    return max(images, key=lambda image: image[0])[1]


def package_config(platform):
    config = {"bundle": {
        "active": True,
        "icon": [
            "icons/v2-ci/32x32.png",
            "icons/v2-ci/128x128.png",
            "icons/v2-ci/128x128@2x.png",
            "icons/v2-ci/icon.icns",
            "icons/v2-ci/icon.ico",
        ],
    }}
    bundle = config["bundle"]
    if platform == "linux":
        bundle["linux"] = {"deb": {"depends": ["libpulse0"]}}
    elif platform == "macos":
        bundle["externalBin"] = ["binaries/lan-audio-macos-capture"]
        bundle["macOS"] = {"minimumSystemVersion": "13.0", "signingIdentity": "-"}
    return config


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("linux", "macos", "windows"), required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        version = validate_version(ROOT)
        icon = largest_square_png((TAURI / "icons" / "icon.ico").read_bytes())
        args.output.mkdir(parents=True, exist_ok=True)
        (args.output / "icon-source.png").write_bytes(icon)
        (args.output / "tauri.package.json").write_text(
            json.dumps(package_config(args.platform), indent=2) + "\n", encoding="utf-8"
        )
    except (KeyError, OSError, UnicodeError, ValueError) as error:
        parser.exit(1, f"v2 packaging preflight: {error}\n")
    print(version)


if __name__ == "__main__":
    main()
