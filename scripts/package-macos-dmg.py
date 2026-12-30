#!/usr/bin/env python3
"""Build and mount-check single-architecture ReelNest drag-to-install images."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

from size_manifest import manifest

SCRIPTS = Path(__file__).resolve().parent
BUILD = SCRIPTS.parent / "apps/client/build/macos"
DEFAULT_APP = BUILD / "Build/Products/Release/ReelNest.app"
DEFAULT_OUTPUT = BUILD / "packages"
verify = runpy.run_path(str(SCRIPTS / "verify-macos-release.py"))["verify"]
release = runpy.run_path(str(SCRIPTS / "macos-release.py"))
POSITIONS = {"ReelNest.app": (162, 215), "Applications": (478, 215)}


def inspect_volume(mount, arch, background, grants):
    from ds_store import DSStore

    allowed = {*POSITIONS, ".DS_Store", ".background.png", ".VolumeIcon.icns",
               ".fseventsd", ".Trashes", ".Spotlight-V100", ".HFS+ Private Directory Data\r"}
    extras = {item.name for item in mount.iterdir()} - allowed
    if extras:
        raise SystemExit(f"Unexpected DMG content: {extras}")
    link = mount / "Applications"
    app = mount / "ReelNest.app"
    if app.is_symlink() or not link.is_symlink() or os.readlink(link) != "/Applications":
        raise SystemExit("Invalid application or Applications link")
    for name in (".DS_Store", ".background.png", ".VolumeIcon.icns"):
        path = mount / name
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Missing Finder asset: {name}")
    if (mount / ".background.png").read_bytes() != background.read_bytes():
        raise SystemExit("Unexpected installer background")
    with DSStore.open(str(mount / ".DS_Store"), "r") as store:
        for name, position in POSITIONS.items():
            if tuple(store[name]["Iloc"]) != position:
                raise SystemExit(f"Incorrect Finder position: {name}")
    report = verify(app, {arch})
    if release["permissions"](app) != grants:
        raise SystemExit("App entitlements changed")
    data = manifest(app, None)
    if data["architectures"] != [arch]:
        raise SystemExit("Unexpected architecture in mounted app")
    data.update(input=app.name, machoFileCount=report["machoFileCount"],
                signatureVerified=True, finderLayoutVerified=True)
    return data


def package(app, output, arch, grants):
    from dmgbuild import build_dmg

    output.mkdir(parents=True, exist_ok=True)
    chip = "Apple Silicon" if arch == "arm64" else "Intel"
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        root = Path(tmp)
        sliced = root / "ReelNest.app"
        image = root / f"ReelNest-macos-{arch}.dmg"
        background = root / "background.png"
        subprocess.run(["ditto", "--arch", arch, app, sliced], check=True)
        verify(sliced, {arch})
        subprocess.run(["swift", SCRIPTS / "dmg-background.swift", f"{chip} · {arch}",
                        background], check=True)
        build_dmg(str(image), f"ReelNest {chip}", settings={
            "format": "UDZO", "compression_level": 9,
            "files": [str(sliced)], "symlinks": {"Applications": "/Applications"},
            "background": str(background), "icon": str(sliced / "Contents/Resources/AppIcon.icns"),
            "window_rect": ((140, 140), (640, 380)), "icon_locations": POSITIONS,
            "icon_size": 104, "text_size": 13,
        })
        subprocess.run(["hdiutil", "verify", image], check=True)
        mount = root / "mounted"
        mount.mkdir()
        subprocess.run(["hdiutil", "attach", image, "-readonly", "-nobrowse",
                        "-mountpoint", mount], check=True)
        try:
            data = inspect_volume(mount, arch, background, grants)
        finally:
            subprocess.run(["hdiutil", "detach", mount], check=True)
        checksum = hashlib.sha256(image.read_bytes()).hexdigest()
        data.update(archive=image.name, archiveBytes=image.stat().st_size, sha256=checksum)
        sidecar = image.with_suffix(".dmg.sha256")
        sidecar.write_text(f"{checksum}  {image.name}\n", encoding="ascii")
        listing = image.with_suffix(".dmg.manifest.json")
        listing.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        for item in (image, listing, sidecar):
            item.replace(output / item.name)
        print(image.name, data["archiveBytes"], checksum)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=DEFAULT_APP)
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--architecture", nargs="+", choices=("arm64", "x86_64"),
                        default=("arm64", "x86_64"))
    args = parser.parse_args()
    if sys.platform != "darwin":
        raise SystemExit("macOS DMG packaging requires macOS and hdiutil")
    app = args.app.resolve()
    if not app.is_dir():
        raise SystemExit(f"App bundle does not exist: {app}")
    grants = release["check_signature"](app, False)
    for arch in dict.fromkeys(args.architecture):
        package(app, args.output_dir.resolve(), arch, grants)


if __name__ == "__main__":
    main()
