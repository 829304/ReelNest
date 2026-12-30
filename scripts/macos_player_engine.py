"""Stage a macOS child-engine adapter without editing Pub or the Flutter SDK."""
from pathlib import Path
import shutil
import subprocess
import tempfile

PLUGIN = "desktop_multi_window"
VERSION = "0.3.1"
ORIGINAL = "let flutterViewController = FlutterViewController(project: project)"
REPLACEMENT = """// ReelNest: own the child engine's text input connection until view detachment.
        let engine = ReelNestPlayerEngine(name: "io.flutter", project: project, allowHeadlessExecution: false)
        let flutterViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)"""


def stage(client: Path):
    packages = client.resolve() / "macos/Flutter/ephemeral/Packages"
    manifest = packages / "FlutterGeneratedPluginSwiftPackage/Package.swift"
    link = packages / ".packages" / f"{PLUGIN}-{VERSION}"
    source = manifest.read_text()
    upstream = f'.package(name: "{PLUGIN}", path: "../.packages/{link.name}")'
    adapted = f'.package(name: "{PLUGIN}", path: "../ReelNestPlayer/{PLUGIN}")'
    if not link.is_symlink() or source.count(upstream) + source.count(adapted) != 1:
        raise RuntimeError("Review desktop_multi_window 0.3.1 SwiftPM integration")
    original = link.resolve(strict=True)
    relative = Path("Sources") / PLUGIN / "FlutterMultiWindowPlugin.swift"
    code = (original / relative).read_text()
    if code.count(ORIGINAL) != 1:
        raise RuntimeError("Review child window creation in desktop_multi_window")
    target = packages / "ReelNestPlayer" / PLUGIN
    if target.resolve() != target or any(p.is_symlink() for p in target.rglob("*")):
        raise RuntimeError("Refusing to write through a plugin symlink")
    target.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(original / "Package.swift", target / "Package.swift")
    shutil.copytree(original / "Sources", target / "Sources", dirs_exist_ok=True)
    (target / relative).write_text(code.replace(ORIGINAL, REPLACEMENT))
    shutil.copyfile(client / "macos/PlayerEngine.swift",
                    (target / relative).with_name("PlayerEngine.swift"))
    if upstream in source:
        manifest.write_text(source.replace(upstream, adapted))


def verify_player_engine(binary: Path):
    """Fail packaging if Flutter regenerated the Swift manifest during build."""
    with tempfile.TemporaryDirectory() as folder:
        for arch in ("arm64", "x86_64"):
            thin = Path(folder) / arch
            subprocess.run(["lipo", binary, "-thin", arch, "-output", thin], check=True)
            if b"ReelNestPlayerEngine" not in thin.read_bytes():
                raise RuntimeError(f"{arch} missing player engine adapter")


if __name__ == "__main__":
    stage(Path(__file__).resolve().parents[1] / "apps/client")
