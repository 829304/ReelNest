"""Stage the pinned media_kit macOS plugin with image codecs and LGPL filters."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent / "Flutter/ephemeral"
PLUGIN = "media_kit_libs_macos_video"
CACHE = ROOT / "reelnest-media"
RUNTIME = "https://github.com/media-kit/libmpv-darwin-build/releases/download/v0.6.0/libmpv-xcframeworks_v0.6.0_macos-universal-video-full.tar.gz"
FFMPEG = "https://ffmpeg.org/releases/ffmpeg-6.0.tar.xz"
FILTERS = (
    "overlay,equalizer,biquad,firequalizer,volume,aresample,aformat,scale,format,"
    "geq,unsharp,hflip,vflip,atadenoise,deband,tonemap,lut3d,yadif,bwdif,"
    "transpose,crop,pad,fps"
)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def extract(url, checksum, dest):
    archive = CACHE / url.split("/")[-1]
    if not archive.exists() or digest(archive) != checksum:
        download = dest / "download"
        subprocess.run(["curl", "-fLsS", "--retry", "2", "--max-time", "240",
                        url, "-o", download], check=True)
        if digest(download) != checksum:
            raise RuntimeError(f"Invalid checksum for {url}")
        download.replace(archive)
    subprocess.run(["tar", "xf", archive, "--strip-components", "1", "-C", dest],
                   check=True)


def build_filter(source, arch):
    build = source.parent / arch
    build.mkdir()
    flags = f"-arch {arch} -mmacosx-version-min=12.0"
    subprocess.run([
        source / "configure", "--disable-autodetect", "--disable-all",
        "--disable-x86asm", "--disable-debug", "--disable-static",
        "--enable-shared", "--enable-pthreads", "--enable-pic", "--enable-version3",
        "--enable-avfilter", "--enable-swscale", "--enable-swresample",
        f"--enable-filter={FILTERS}", "--enable-cross-compile", "--target-os=darwin",
        f"--arch={arch}", "--cc=clang", f"--extra-cflags={flags}",
        f"--extra-ldflags={flags}",
    ], cwd=build, check=True)
    components = (build / "config_components.h").read_text()
    for name in FILTERS.split(","):
        if f"#define CONFIG_{name.upper()}_FILTER 1" not in components:
            raise RuntimeError(f"Missing filter {name}")
    library = "libavfilter/libavfilter.9.dylib"
    subprocess.run(["make", "-s", "-j6", library], cwd=build, check=True)
    return build / library


def link(inputs, output):
    def install_name(name):
        return f"@rpath/{name}.framework/Versions/A/{name}"

    subprocess.run(["lipo", "-create", *inputs, "-output", output], check=True)
    args = ["install_name_tool", "-id", install_name("Avfilter")]
    for name, major in [("Swscale", 7), ("Swresample", 4), ("Avutil", 58)]:
        original = f"/usr/local/lib/lib{name.lower()}.{major}.dylib"
        args.extend(["-change", original, install_name(name)])
    subprocess.run([*args, output], check=True)


def stage(plugin, target):
    macos = target / "macos"
    frameworks = macos / "Frameworks"
    frameworks.mkdir(parents=True)
    shutil.copy(plugin / "LICENSE", target)
    shutil.copytree(plugin / "macos/Classes", macos / "Classes")
    spec = f"{PLUGIN}.podspec"
    shutil.copy(plugin / "macos" / spec, macos)
    # The original podspec invokes make to populate Frameworks.
    (macos / "Makefile").write_text("all:\n\t@test -d Frameworks/Mpv.xcframework\n")
    extract(RUNTIME, "20c5add312f4cdb2a9cbf589fcf4495973575db3d90a140747c331690156364e",
            frameworks)
    headers = frameworks / ".symlinks/mpv"
    headers.mkdir(parents=True)
    (headers / "macos").symlink_to("../../Mpv.xcframework/macos-arm64_x86_64")
    source = target.parent / "ffmpeg"
    source.mkdir()
    extract(FFMPEG, "57be87c22d9b49c112b6d24bc67d42508660e6b718b3db89c44e47e289137082",
            source)
    slices = [build_filter(source, arch) for arch in ("arm64", "x86_64")]
    link(slices, frameworks / "Avfilter.xcframework/macos-arm64_x86_64/Avfilter.framework/Versions/A/Avfilter")


def main():
    plugin = ROOT / ".symlinks/plugins" / PLUGIN
    upstream = plugin.resolve(strict=True)
    if "MPV_XCFRAMEWORKS_VERSION=v0.6.0" not in (upstream / "macos/Makefile").read_text():
        raise RuntimeError("Review media_kit framework versions before upgrading")
    CACHE.mkdir(exist_ok=True)
    target = CACHE / f"{upstream.name}-{digest(Path(__file__))}"
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as temp:
            staged = Path(temp) / PLUGIN
            stage(upstream, staged)
            staged.rename(target)
    # Redirect only the generated CocoaPods link, never the shared Pub cache.
    replacement = plugin.with_suffix(".staged")
    replacement.symlink_to(target)
    os.replace(replacement, plugin)


if __name__ == "__main__":
    main()
