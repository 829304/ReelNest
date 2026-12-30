#!/usr/bin/env python3
"""Validate and package the relocatable Linux Release bundle."""

from __future__ import annotations

import argparse
import hashlib
import posixpath
from pathlib import Path
import stat
import tarfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BUNDLE = ROOT / "apps/client/build/linux/x64/release/bundle"
DEFAULT_DESTINATION = ROOT / "apps/client/build/reelnest-linux-x64.tar.gz"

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
    ".pdb", ".sqlite", ".sqlite3", ".wal", ".shm", ".journal",
    ".sqlite-wal", ".sqlite-shm", ".sqlite-journal",
}


def fail(message: str) -> None:
    raise SystemExit(message)


def is_within(path: Path, parent: Path) -> bool:
    try:
        path.resolve(strict=False).relative_to(parent.resolve())
    except ValueError:
        return False
    return True


def validate_bundle(bundle: Path) -> None:
    if not bundle.is_dir():
        fail(f"Linux Release bundle does not exist: {bundle}")

    # Flutter's Linux bundle installs the AOT library below lib/. Windows uses
    # data/app.so, but that layout does not apply to the Linux runner.
    required = (bundle / "reelnest", bundle / "lib/libapp.so")
    missing = [str(path.relative_to(bundle)) for path in required if not path.is_file()]
    if missing:
        fail("Linux Release bundle is missing: " + ", ".join(missing))

    executable = bundle / "reelnest"
    if not executable.stat().st_mode & stat.S_IXUSR:
        fail("Linux executable is not user-executable: reelnest")

    header = executable.read_bytes()[:20]
    if len(header) < 20 or header[:4] != b"\x7fELF":
        fail("Linux executable is not an ELF binary: reelnest")
    if header[4] != 2 or header[5] != 1:
        fail("Linux executable must be a little-endian 64-bit ELF binary")
    machine = int.from_bytes(header[18:20], "little")
    if machine != 62:
        fail(f"Linux executable has unexpected ELF machine type: {machine}")

    violations: list[str] = []
    for path in bundle.rglob("*"):
        relative = path.relative_to(bundle)
        segments = {segment.lower() for segment in relative.parts}
        if segments & FORBIDDEN_SEGMENTS or path.suffix.lower() in FORBIDDEN_SUFFIXES:
            violations.append(str(relative))
        if path.is_symlink() and not is_within(path, bundle):
            violations.append(f"{relative} -> {path.resolve(strict=False)}")
    if violations:
        fail("Release bundle contains forbidden or escaping paths:\n" + "\n".join(violations))


def write_checksum(archive: Path) -> Path:
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    checksum_path = archive.with_name(archive.name + ".sha256")
    checksum_path.write_text(f"{checksum}  {archive.name}\n", encoding="utf-8")
    return checksum_path


def verify_archive(archive_path: Path) -> None:
    with tarfile.open(archive_path, "r:gz") as archive:
        members = archive.getmembers()
        names = [member.name for member in members]
    required = {"reelnest", "lib/libapp.so"}
    normalized = {name.rstrip("/") for name in names}
    missing = sorted(required - normalized)
    if missing:
        fail("Linux archive is missing: " + ", ".join(missing))
    top_level = {Path(name).parts[0] for name in names if Path(name).parts}
    unexpected = sorted(top_level - {"reelnest", "data", "lib"})
    if unexpected:
        fail("Linux archive contains unexpected top-level entries: " + ", ".join(unexpected))
    unsafe: list[str] = []
    for member in members:
        name = member.name
        parts = Path(name).parts
        if (
            Path(name).is_absolute()
            or ".." in parts
            or set(part.lower() for part in parts) & FORBIDDEN_SEGMENTS
            or Path(name).suffix.lower() in FORBIDDEN_SUFFIXES
        ):
            unsafe.append(name)
            continue
        if member.issym() or member.islnk():
            target = posixpath.normpath(posixpath.join(posixpath.dirname(name), member.linkname))
            target_parts = Path(target).parts
            if (
                posixpath.isabs(member.linkname)
                or target == ".."
                or target.startswith("../")
                or ".." in target_parts
                or set(part.lower() for part in target_parts) & FORBIDDEN_SEGMENTS
            ):
                unsafe.append(f"{name} -> {member.linkname}")
    if unsafe:
        fail("Linux archive contains forbidden or unsafe paths: " + ", ".join(unsafe))


def package(bundle: Path, destination: Path) -> None:
    validate_bundle(bundle)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        fail(f"Archive already exists, refusing to overwrite: {destination}")
    with tarfile.open(destination, "w:gz") as archive:
        for path in sorted(bundle.iterdir()):
            archive.add(path, arcname=path.name, recursive=True)
    verify_archive(destination)
    checksum_path = write_checksum(destination)
    print(f"{destination}  {destination.stat().st_size / 1e6:.2f} MB")
    print(f"{checksum_path}  {checksum_path.read_text(encoding='utf-8').strip()}")


def installer(archive: Path):
    destination = archive.parent / "reelnest-linux-installer-x64.pyz"
    source = Path(__file__).with_name("linux_installer.py").read_text(encoding="utf-8")
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    with zipfile.ZipFile(destination, "x") as package_file:
        package_file.writestr("__main__.py", source.replace("@PAYLOAD_SHA256@", checksum))
        package_file.write(archive, "release.tar.gz")
    write_checksum(destination)
    print(destination, destination.stat().st_size)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--destination", type=Path, default=DEFAULT_DESTINATION)
    parser.add_argument("--installer", action="store_true")
    args = parser.parse_args()
    package(args.bundle.resolve(), args.destination.resolve())
    if args.installer:
        installer(args.destination.resolve())


if __name__ == "__main__":
    main()
