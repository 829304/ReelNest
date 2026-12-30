#!/usr/bin/env python3
"""Build and verify a local ReelNest macOS Release from any working directory."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import sys
import tempfile

SCRIPTS = Path(__file__).resolve().parent
if str(SCRIPTS) not in sys.path:
    sys.path.insert(0, str(SCRIPTS))
from size_manifest import manifest
from macos_player_engine import stage, verify_player_engine


ROOT = SCRIPTS.parent
CLIENT = ROOT / "apps/client"
FLUTTER_SDK = Path(os.environ.get("FLUTTER_ROOT", ROOT / ".fvm/macos"))
FLUTTER = FLUTTER_SDK / "bin/flutter"
APP = CLIENT / "build/macos/Build/Products/Release/ReelNest.app"
FRAMEWORK = Path("Contents/Frameworks/App.framework")
BUNDLE = "io.github.user829304.reelnest"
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


def run(*args, **options):
    return subprocess.run(args, cwd=CLIENT, check=True, **options)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def permissions(app):
    data = run("codesign", "-d", "--entitlements", "-", "--xml", app, stdout=subprocess.PIPE)
    # Use the raw plist rather than codesign's human-readable dump.
    return plistlib.loads(data.stdout)


def validate_payload(app):
    """Reject user data, build intermediates, and escaping links in a bundle."""
    if not app.is_dir() or not (app / "Contents").is_dir():
        raise SystemExit(f"Invalid macOS app bundle: {app}")
    violations = []
    app_root = app.resolve()
    for path in app.rglob("*"):
        relative = path.relative_to(app)
        segments = {part.lower() for part in relative.parts}
        if segments & FORBIDDEN_SEGMENTS or path.suffix.lower() in FORBIDDEN_SUFFIXES:
            violations.append(str(relative))
        if path.is_symlink():
            target = path.resolve(strict=False)
            try:
                target.relative_to(app_root)
            except ValueError:
                violations.append(f"{relative} -> {target}")
    if violations:
        raise SystemExit(
            "macOS Release contains forbidden user data or escaping links:\n"
            + "\n".join(sorted(violations))
        )


def check_signature(app, repair):
    args = ["codesign", "--verify", "--deep", "--strict", "--verbose=1", app]
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode:
        # codesign can write the failure to stderr and the modified path to stdout.
        lines = result.stderr.splitlines() + result.stdout.splitlines()
        errors = [line for line in lines if not line.startswith("--")]
        print("\n".join(errors), file=sys.stderr)
        expected = [f"{app}: nested code is modified or invalid",
                    f"file modified: {app / FRAMEWORK}"]
        if not repair or errors != expected:
            raise SystemExit("Signature check failed. No changes made to the signature.")
        info = run("codesign", "-dvv", app, capture_output=True, text=True).stderr.splitlines()
        if "Signature=adhoc" not in info or f"Identifier={BUNDLE}" not in info:
            raise SystemExit("Refusing to change a non-local signature.")
        run("codesign", "--verify", "--strict", app / FRAMEWORK)
        before = permissions(app)
        run("codesign", "--force", "--sign", "-",
            "--preserve-metadata=identifier,entitlements,flags,runtime", app)
        if permissions(app) != before:
            raise SystemExit("Signing changed entitlements.")
        run(*args, capture_output=True)
    values = permissions(app)
    for key in ("app-sandbox", "network.client", "files.user-selected.read-write",
                "files.bookmarks.app-scope"):
        if values.get("com.apple.security." + key) is not True:
            raise SystemExit("Missing entitlement: " + key)
    return values


def smoke(app, entitlements):
    # Reuse only this dedicated smoke-test container. Never open the user's app.
    identifier = BUNDLE + ".qa.releasesmoke"
    with tempfile.TemporaryDirectory(prefix="reelnest-smoke-") as tmp:
        copy = Path(tmp).resolve() / "ReelNestSmoke.app"
        run("ditto", app, copy)
        plist = copy / "Contents/Info.plist"
        info = plistlib.loads(plist.read_bytes())
        info["CFBundleIdentifier"] = identifier
        plist.write_bytes(plistlib.dumps(info))
        grants = copy.parent / "entitlements.plist"
        grants.write_bytes(plistlib.dumps(entitlements))
        run("codesign", "--force", "--sign", "-", "--identifier", identifier,
            "--entitlements", grants, copy)
        if check_signature(copy, False) != entitlements:
            raise SystemExit("Smoke copy has different entitlements.")
        if digest(copy / FRAMEWORK / "App") != digest(app / FRAMEWORK / "App"):
            raise SystemExit("Smoke copy has different AOT code.")
        run("swift", ROOT / "scripts/macos-smoke.swift", copy, identifier, timeout=90)


def package(arch, grants, launch):
    output = CLIENT / "build/macos/packages"
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        archive = Path(tmp) / f"ReelNest-macos-{arch}.zip"
        # ditto preserves framework symlinks and the original signed slices.
        run("ditto", "--arch", arch, "-c", "-k", "--keepParent", APP, archive)
        extracted = Path(tmp) / APP.name
        run("ditto", "-x", "-k", archive, tmp)
        validate_payload(extracted)
        if check_signature(extracted, False) != grants:
            raise SystemExit("Package has different entitlements.")
        size = 0
        for path in extracted.rglob("*"):
            if path.is_symlink() or not path.is_file():
                continue
            size += path.stat().st_size
            with path.open("rb") as binary:
                if binary.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                    continue
            if run("lipo", "-archs", path, capture_output=True, text=True).stdout.strip() != arch:
                raise SystemExit(f"Unexpected architecture in {path}")
        if launch and arch == platform.machine():
            smoke(extracted, grants)
        target = output / archive.name
        archive.replace(target)
        size_data = manifest(extracted, None)
        size_data["input"] = f"{APP.name} ({arch})"
        size_data["archiveBytes"] = target.stat().st_size
        manifest_path = target.with_name(target.name + ".manifest.json")
        manifest_path.write_text(
            json.dumps(size_data, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"{target}  ZIP {target.stat().st_size / 1e6:.2f} MB  app {size / 1e6:.2f} MB")
        print(f"{manifest_path}  files {size_data['fileCount']}  architectures {size_data['architectures']}")


def resolve_packages(pins, offline):
    # Flutter SDK packages pin a few transitive dependencies. Keep the
    # Windows/Linux lock intact and enforce all hashes on macOS too.
    lock = CLIENT / "pubspec.lock"
    original = lock.read_bytes()
    text = original.decode()
    for package, values in pins.items():
        pattern = rf"(?ms)^  {re.escape(package)}:\n(?:^    [^\n]*\n)+"
        match = re.search(pattern, text)
        if not match:
            raise SystemExit(f"Missing locked package {package}")
        block = match.group()
        for key, value in values.items():
            block, count = re.subn(rf"(?m)^( +{key}: )[^\n]+$",
                                   lambda m: m[1] + json.dumps(value), block)
            if count != 1:
                raise SystemExit(f"Check macOS lock pin {package}.{key}")
        text = text[:match.start()] + block + text[match.end():]
    try:
        lock.write_bytes(text.encode())
        run(FLUTTER, "pub", "get", "--enforce-lockfile", *(["--offline"] if offline else []))
    finally:
        lock.write_bytes(original)


def check_engine():
    def uuids(binary):
        output = run("dwarfdump", "--uuid", binary, capture_output=True, text=True).stdout
        return set(re.findall(r"UUID: ([A-Fa-f0-9-]+) \(([^)]+)\)", output))

    xc = FLUTTER_SDK / "bin/cache/artifacts/engine/darwin-x64-release/FlutterMacOS.xcframework"
    expected = uuids(xc / "macos-arm64_x86_64/FlutterMacOS.framework/FlutterMacOS")
    actual = uuids(APP / "Contents/Frameworks/FlutterMacOS.framework/FlutterMacOS")
    if not actual or actual != expected:
        raise SystemExit("Bundled FlutterMacOS does not match the pinned SDK. Rebuild before packaging.")


def build(config, offline):
    # Different Flutter releases reorder plugin registrations on all three
    # desktops. Drop ordering-only churn after the native build.
    paths = [CLIENT / "macos/Flutter/GeneratedPluginRegistrant.swift"]
    for platform_name in ("windows", "linux"):
        paths.extend((CLIENT / platform_name / "flutter").glob("generated_*"))
    before = {path: path.read_bytes() for path in paths if path.is_file()}
    try:
        resolve_packages(config["pins"], offline)
        stage(CLIENT)
        run("ruby", "macos/test/media_kit_viewport_test.rb")
        run(FLUTTER, "build", "macos", "--release", "--no-pub")
    finally:
        for path, data in before.items():
            if path.is_file() and sorted(path.read_bytes().splitlines()) == sorted(data.splitlines()):
                if path.read_bytes() != data:
                    path.write_bytes(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Use cached pub packages")
    parser.add_argument("--smoke", action="store_true", help="Launch an isolated copy")
    parser.add_argument("--package", nargs="+", choices=("arm64", "x86_64"),
                        help="Export verified single-architecture ZIPs from the universal build")
    parser.add_argument("--package-existing", action="store_true",
                        help="Package an already-built universal App without rebuilding it")
    parser.add_argument("--repair-adhoc", action="store_true",
                        help="Repair only a stale local App.framework seal")
    args = parser.parse_args()
    if sys.platform != "darwin" or not FLUTTER.is_file():
        raise SystemExit("Requires macOS and .fvm/macos or FLUTTER_ROOT (see docs/DEVELOPMENT.zh-CN.md).")
    version = json.loads(run(FLUTTER, "--version", "--machine", stdout=subprocess.PIPE).stdout)
    config = json.loads((CLIENT / "macos/flutter.json").read_text())
    if version["frameworkVersion"] != config["flutter"] or version["engineRevision"] != config["engine"]:
        raise SystemExit("Flutter SDK or engine does not match apps/client/macos/flutter.json")
    if not args.package_existing:
        build(config, args.offline)
    check_engine()
    verify_player_engine(APP / "Contents/MacOS/ReelNest")
    validate_payload(APP)
    info = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != BUNDLE:
        raise SystemExit("Unexpected product bundle identifier")
    grants = check_signature(APP, args.repair_adhoc)
    print(APP, version["frameworkVersion"], info["CFBundleShortVersionString"], flush=True)
    run("lipo", "-archs", APP / "Contents/MacOS/ReelNest")
    for file in [APP / "Contents/MacOS/ReelNest", APP / FRAMEWORK / "App"]:
        print("SHA256", digest(file), file.relative_to(APP), flush=True)
    if args.smoke:
        smoke(APP, grants)
    for arch in dict.fromkeys(args.package or []):
        package(arch, grants, args.smoke)


if __name__ == "__main__":
    main()
