#!/usr/bin/env python3
"""Verify an already-built macOS Release app before archiving it."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess


FORBIDDEN_SEGMENTS = {
    "userdata",
    "credentials",
    "cache",
    "temp",
    "log",
    ".dart_tool",
    "pods",
    "ephemeral",
    "deriveddata",
    "xcuserdata",
}
FORBIDDEN_SUFFIXES = {
    ".pdb",
    ".sqlite",
    ".sqlite3",
    ".wal",
    ".shm",
    ".journal",
    ".sqlite-wal",
    ".sqlite-shm",
    ".sqlite-journal",
}
MACHO_MAGICS = {
    b"\xcf\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf",
    b"\xca\xfe\xba\xbe",
    b"\xbe\xba\xfe\xca",
    b"\xca\xfe\xba\xbf",
    b"\xbf\xba\xfe\xca",
}
EXPECTED_ARCHITECTURES = {"arm64", "x86_64"}
EXPECTED_BUNDLE_ID = "io.github.user829304.reelnest"


def fail(message: str) -> None:
    raise SystemExit(message)


def validate_payload(app: Path) -> list[Path]:
    if not app.is_dir() or not (app / "Contents").is_dir():
        fail(f"Invalid macOS app bundle: {app}")
    root = app.resolve()
    macho_files: list[Path] = []
    violations: list[str] = []
    for path in app.rglob("*"):
        relative = path.relative_to(app)
        segments = {part.lower() for part in relative.parts}
        if segments & FORBIDDEN_SEGMENTS or path.suffix.lower() in FORBIDDEN_SUFFIXES:
            violations.append(str(relative))
        if path.is_symlink():
            try:
                path.resolve(strict=False).relative_to(root)
            except ValueError:
                violations.append(f"{relative} -> {path.resolve(strict=False)}")
            continue
        if path.is_file():
            with path.open("rb") as handle:
                if handle.read(4) in MACHO_MAGICS:
                    macho_files.append(path)
    if violations:
        fail("macOS Release contains forbidden user data or escaping links:\n" +
             "\n".join(sorted(violations)))
    return macho_files


def architecture(path: Path) -> set[str]:
    result = subprocess.run(
        ["lipo", "-archs", str(path)],
        check=True,
        capture_output=True,
        text=True,
    )
    return set(re.findall(r"\b(?:arm64|x86_64)\b", result.stdout + result.stderr))


def verify(app: Path) -> dict[str, object]:
    macho_files = validate_payload(app)
    info_path = app / "Contents/Info.plist"
    if not info_path.is_file():
        fail("macOS app is missing Contents/Info.plist")
    info = plistlib.loads(info_path.read_bytes())
    if info.get("CFBundleIdentifier") != EXPECTED_BUNDLE_ID:
        fail(f"Unexpected macOS bundle identifier: {info.get('CFBundleIdentifier')!r}")
    executable = app / "Contents/MacOS/ReelNest"
    framework = app / "Contents/Frameworks/App.framework/App"
    for required in (executable, framework):
        if not required.is_file():
            fail(f"macOS app is missing required binary: {required.relative_to(app)}")
    macho_paths = {path.resolve() for path in macho_files}
    for required in (executable, framework):
        if required.resolve() not in macho_paths:
            fail(f"Required macOS binary is not a Mach-O file: {required.relative_to(app)}")
    subprocess.run(
        ["codesign", "--verify", "--deep", "--strict", "--verbose=1", str(app)],
        check=True,
    )
    checked = {}
    for path in macho_files:
        arches = architecture(path.resolve())
        if not EXPECTED_ARCHITECTURES <= arches:
            fail(
                f"{path.relative_to(app)} is missing architectures "
                f"{sorted(EXPECTED_ARCHITECTURES - arches)}: {sorted(arches)}"
            )
        checked[str(path.relative_to(app))] = sorted(arches)
    return {
        "app": str(app),
        "bundleIdentifier": info["CFBundleIdentifier"],
        "machoFileCount": len(macho_files),
        "checkedBinaries": checked,
        "signatureVerified": True,
        "payloadWhitelistVerified": True,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--json", type=Path, help="Write a machine-readable report")
    args = parser.parse_args()
    report = verify(args.app.resolve())
    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(rendered, encoding="utf-8")
    print(rendered, end="")


if __name__ == "__main__":
    main()
