#!/usr/bin/env python3
"""Create a deterministic size manifest for a ReelNest source tree or bundle.

The command intentionally performs no builds. It can inspect a source root, a
Release bundle, or an archive that already exists. The JSON output contains
only paths relative to the inspected root, sizes, and coarse categories.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import tarfile
import zipfile

EXCLUDED_SEGMENTS = {".dart_tool", "build", "Pods", "ephemeral", "DerivedData", "xcuserdata"}


def category(path: Path) -> str:
    parts = {part.lower() for part in path.parts}
    suffix = path.suffix.lower()
    if "assets" in parts or suffix in {".png", ".jpg", ".jpeg", ".gif", ".svg", ".ttf", ".otf"}:
        return "assets"
    if "data" in parts or "flutter_assets" in parts:
        return "runtime-data"
    if any(part.endswith(".framework") for part in parts):
        return "native"
    if suffix in {".dll", ".dylib", ".so", ".framework", ".a"}:
        return "native"
    if suffix in {".exe", ".app", ".bin"} or path.name in {"reelnest", "App", "app.so"}:
        return "executable"
    if suffix in {".dart", ".swift", ".m", ".mm", ".h", ".cpp", ".cmake", ".yaml", ".yml"}:
        return "source"
    return "other"


def architecture(data: bytes) -> str | None:
    if data[:2] == b"MZ" and len(data) >= 0x40:
        offset = int.from_bytes(data[0x3C:0x40], "little")
        if offset + 6 <= len(data) and data[offset:offset + 4] == b"PE\x00\x00":
            machine = int.from_bytes(data[offset + 4:offset + 6], "little")
            return {0x8664: "x86_64", 0xAA64: "arm64"}.get(machine, f"PE-0x{machine:04x}")
    if data[:4] == b"\x7fELF" and len(data) >= 20:
        machine = int.from_bytes(data[18:20], "little")
        return {62: "x86_64", 183: "arm64"}.get(machine, f"ELF-{machine}")
    if len(data) >= 8:
        magic = data[:4]
        if magic in {b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"}:
            endian = "little" if magic == b"\xcf\xfa\xed\xfe" else "big"
            machine = int.from_bytes(data[4:8], endian)
            return {0x01000007: "x86_64", 0x0100000C: "arm64"}.get(
                machine, f"Mach-O-0x{machine:08x}"
            )
        if magic in {
            b"\xca\xfe\xba\xbe",
            b"\xbe\xba\xfe\xca",
            b"\xca\xfe\xba\xbf",
            b"\xbf\xba\xfe\xca",
        } and len(data) >= 8:
            endian = "big" if magic in {b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"} else "little"
            count = int.from_bytes(data[4:8], endian)
            record_size = 32 if magic in {b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca"} else 20
            names = []
            for index in range(min(count, 16)):
                start = 8 + index * record_size
                if start + 4 > len(data):
                    break
                cpu = int.from_bytes(data[start:start + 4], endian)
                names.append({0x01000007: "x86_64", 0x0100000C: "arm64"}.get(cpu, f"Mach-O-0x{cpu:08x}"))
            return f"universal[{','.join(sorted(set(names)))}]" if names else "universal"
    return None


def entry(relative: Path, size: int, sample: bytes = b"") -> dict[str, object]:
    value: dict[str, object] = {
        "path": relative.as_posix(),
        "bytes": size,
        "category": category(relative),
    }
    detected = architecture(sample)
    if detected is not None:
        value["architecture"] = detected
    return value


def files_for_root(root: Path) -> list[dict[str, object]]:
    result = []
    for path in root.rglob("*"):
        if not path.is_file() or path.is_symlink():
            continue
        relative = path.relative_to(root)
        if any(part in EXCLUDED_SEGMENTS for part in relative.parts):
            continue
        with path.open("rb") as handle:
            result.append(entry(relative, path.stat().st_size, handle.read(4096)))
    return sorted(result, key=lambda item: (-int(item["bytes"]), str(item["path"])))


def files_for_archive(archive: Path) -> list[dict[str, object]]:
    result = []
    if archive.suffix.lower() == ".zip":
        with zipfile.ZipFile(archive) as handle:
            for item in handle.infolist():
                if item.is_dir():
                    continue
                relative = Path(item.filename)
                with handle.open(item) as stream:
                    result.append(entry(relative, item.file_size, stream.read(4096)))
    else:
        with tarfile.open(archive, "r:*") as handle:
            for item in handle.getmembers():
                if not item.isfile():
                    continue
                relative = Path(item.name)
                stream = handle.extractfile(item)
                result.append(entry(relative, item.size, stream.read(4096) if stream else b""))
                if stream:
                    stream.close()
    return sorted(result, key=lambda item: (-int(item["bytes"]), str(item["path"])))


def manifest(root: Path | None, archive: Path | None) -> dict[str, object]:
    if bool(root) == bool(archive):
        raise SystemExit("Pass exactly one of --root or --archive")
    if root is not None:
        root = root.resolve()
        if not root.is_dir():
            raise SystemExit(f"Directory does not exist: {root}")
        entries = files_for_root(root)
        label = str(root)
    else:
        archive = archive.resolve()  # type: ignore[union-attr]
        if not archive.is_file():
            raise SystemExit(f"Archive does not exist: {archive}")
        entries = files_for_archive(archive)
        label = str(archive)
    by_category: dict[str, int] = {}
    for entry in entries:
        name = str(entry["category"])
        by_category[name] = by_category.get(name, 0) + int(entry["bytes"])
    architectures = sorted(
        {str(entry["architecture"]) for entry in entries if "architecture" in entry}
    )
    result = {
        "input": label,
        "fileCount": len(entries),
        "totalBytes": sum(int(entry["bytes"]) for entry in entries),
        "categoryBytes": dict(sorted(by_category.items())),
        "architectures": architectures,
        "largest": entries[:20],
        "files": entries,
    }
    if archive is not None:
        result["archiveBytes"] = archive.stat().st_size
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--root", type=Path, help="Directory to inspect")
    group.add_argument("--archive", type=Path, help="Existing .zip, .tar.gz, or .tgz to inspect")
    parser.add_argument("--output", type=Path, help="Write JSON instead of stdout")
    args = parser.parse_args()
    value = json.dumps(manifest(args.root, args.archive), ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(value, encoding="utf-8")
    else:
        print(value, end="")


if __name__ == "__main__":
    main()
