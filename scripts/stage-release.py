"""Collect release candidates from one successful Platform builds run. Never publish."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def collect(download, output, sha, legacy=False):
    def artifact(name):
        return download / f"reelnest-{name}-{sha}"

    policy = artifact("linux-runtime-policy") / "reelnest-linux-runtime-policy.json"
    info = json.loads(policy.read_text(encoding="utf-8"))
    deps = info["runtimeDependencies"]
    required = {"libmpv/mpv", "FFmpeg", "GTK 3", "libsecret", "standard C++ runtime"}
    if (info["platform"] != "linux-x86_64" or info["selfContained"] is not False
            or not isinstance(deps, list) or not required.issubset(deps)):
        raise SystemExit("Invalid Linux runtime policy")

    mac = artifact("macos-release")
    if legacy and any(mac.glob("*.dmg*")):
        raise SystemExit("Legacy mode only supports builds predating DMG packaging")
    checksums = []
    for platform, name, arch in (
        ("windows", "reelnest-windows-x64.zip", "x86_64"),
        ("linux", "reelnest-linux-x64.tar.gz", "x86_64"),
        ("macos", "ReelNest-macos-arm64.zip", "arm64"),
        ("macos", "ReelNest-macos-x86_64.zip", "x86_64"),
        ("macos", "ReelNest-macos-arm64.dmg", "arm64"),
        ("macos", "ReelNest-macos-x86_64.dmg", "x86_64"),
    ):
        if legacy and name.endswith(".dmg"):
            continue
        package = artifact(f"{platform}-release") / name
        stem = name if platform == "macos" else name.split(".")[0]
        manifest = package.with_name(stem + ".manifest.json")
        data = json.loads(manifest.read_text(encoding="utf-8"))
        if (package.is_symlink() or not package.is_file()
                or data["architectures"] != [arch]
                or data["archiveBytes"] != package.stat().st_size):
            raise SystemExit(f"Package does not match manifest: {name}")
        checksum = digest(package)
        if name.endswith(".dmg") and (
                data.get("archive") != name or data.get("sha256") != checksum
                or data.get("signatureVerified") is not True
                or data.get("finderLayoutVerified") is not True):
            raise SystemExit(f"Invalid DMG verification report: {name}")
        if platform != "macos" or name.endswith(".dmg"):
            sidecar = package.with_name(name + ".sha256")
            if sidecar.read_text(encoding="utf-8-sig").split() != [checksum, name]:
                raise SystemExit(f"Checksum mismatch: {name}")
        checksums.append(f"{checksum}  {name}\n")
        package.rename(output / name)

    linux_guide = ""
    for platform, extension in (("windows", "zip"), ("linux", "pyz")):
        installer = artifact(f"{platform}-release") / f"reelnest-{platform}-installer-x64.{extension}"
        sidecar = installer.with_name(installer.name + ".sha256")
        if not installer.exists() and not sidecar.exists():
            continue  # Historical runs predate installers.
        if installer.is_symlink() or not installer.is_file() or not sidecar.is_file():
            raise SystemExit(f"Incomplete installer: {installer.name}")
        checksum = digest(installer)
        if sidecar.read_text(encoding="utf-8-sig").split() != [checksum, installer.name]:
            raise SystemExit(f"Checksum mismatch: {installer.name}")
        installer.rename(output / installer.name)
        checksums.append(f"{checksum}  {installer.name}\n")
        if platform == "linux":
            linux_guide = ("Linux 安装向导需要 Python 3.9+ 和 PyGObject（GTK 3）。运行 "
                           f"`python3 {installer.name}`，命令行安装可追加 `--install`。\n\n")

    (output / "SHA256SUMS").write_text("".join(checksums), encoding="utf-8")
    (output / "RELEASE-NOTES.md").write_text(
        "macOS 用户请按芯片选择安装包。Apple Silicon 选 arm64，Intel 选 x86_64。"
        + ("解压 ZIP 后将 ReelNest.app 拖到 Applications。" if legacy else
           "推荐打开 DMG，将 ReelNest.app 拖到 Applications。也可下载 ZIP。")
        + "\n\n"
        "Windows 用户可以选择便携 ZIP 或 ReelNest 安装器 ZIP。\n\n"
        + linux_guide + "Linux x86_64 仍依赖系统运行库，也可直接解压 tar.gz。请在启动前安装 "
        + "、".join(deps) + "。\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id", type=int)
    parser.add_argument("--legacy-no-dmg", action="store_true",
                        help="Collect an older ZIP-only macOS build")
    args = parser.parse_args()
    run = str(args.run_id)
    info = json.loads(subprocess.check_output([
        "gh", "run", "view", run, "--json", "workflowName,conclusion,headSha"
    ]))
    if info["workflowName"] != "Platform builds" or info["conclusion"] != "success":
        raise SystemExit("Expected a successful Platform builds run")
    sha = info["headSha"]
    target = Path(__file__).resolve().parents[1] / "build" / f"release-{run}"
    if target.exists():
        raise SystemExit(f"Output already exists: {target}")
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        download = Path(tmp)
        command = ["gh", "run", "download", run, "--dir", tmp]
        for name in ("windows-release", "linux-release", "macos-release", "linux-runtime-policy"):
            command.extend(["--name", f"reelnest-{name}-{sha}"])
        subprocess.run(command, check=True)
        output = download / "candidate"
        output.mkdir()
        collect(download, output, sha, args.legacy_no_dmg)
        output.rename(target)
    print(f"{target} ({sha})")


if __name__ == "__main__":
    main()
