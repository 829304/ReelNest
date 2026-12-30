"""Run the packaged installer against an isolated application menu and prefix."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tarfile
import tempfile
from unittest.mock import Mock, patch
import zipfile


def rejects(action, *args):
    try:
        action(*args)
    except (ValueError, OSError):
        return
    raise AssertionError("Expected a protected operation to fail")


def smoke(package, tmp, native):
    data = tmp / "share"
    prefix = tmp / "My Apps"
    root = prefix / "ReelNest"
    os.environ.update(HOME=str(tmp), XDG_DATA_HOME=str(data), XDG_CONFIG_HOME=str(tmp / "config"),
                      XDG_CACHE_HOME=str(tmp / "cache"))
    module = runpy.run_path(str(package))
    with zipfile.ZipFile(package) as archive:
        payload = archive.read("release.tar.gz")
    change = module["change"]
    entry = data / "applications" / (module["APP_ID"] + ".desktop")
    if native:
        subprocess.run([sys.executable, package, "--check"], check=True)
        module["wizard"](prefix, payload, [], smoke=True)
        assert (root / "reelnest").is_file() and entry.is_file()
        subprocess.run([sys.executable, package, "--install", "--prefix", prefix], check=True)
        subprocess.run(["desktop-file-validate", entry], check=True)
    else:
        change(prefix, payload)
    assert entry.read_text() == module["desktop"](root)
    assert os.access(root / "reelnest", os.X_OK)
    sentinel = data / "library.sqlite"
    sentinel.write_text("keep")
    change(prefix, payload)
    assert sentinel.read_text() == "keep"
    foreign = root / "personal.txt"
    foreign.write_text("safe")
    rejects(change, prefix, payload)
    rejects(change, prefix, None)
    assert foreign.read_text() == "safe"
    foreign.unlink()
    rejects(change, prefix, b"invalid")
    before = root.stat().st_ino
    with patch.dict(change.__globals__, write_entry=Mock(side_effect=OSError("injected"))):
        rejects(change, prefix, payload)
    assert before == root.stat().st_ino and entry.read_text() == module["desktop"](root)
    entry.write_text("custom")
    rejects(change, prefix, payload)
    rejects(change, prefix, None)
    assert entry.read_text() == "custom"
    entry.write_text(module["desktop"](root))
    for name, kind in (("../escape", tarfile.REGTYPE), ("data/link", tarfile.SYMTYPE)):
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w:gz") as archive:
            item = tarfile.TarInfo(name)
            item.type = kind
            item.linkname = "/tmp"
            archive.addfile(item)
        bad = buf.getvalue()
        with patch.dict(change.__globals__, PAYLOAD_HASH=hashlib.sha256(bad).hexdigest()):
            rejects(change, prefix, bad)
    if native:
        subprocess.run([sys.executable, package, "--uninstall", "--prefix", prefix], check=True)
    else:
        change(prefix, None)
    assert not entry.exists() and not root.exists() and sentinel.read_text() == "keep"
    root.symlink_to(data, target_is_directory=True)
    rejects(change, prefix, payload)
    assert sentinel.read_text() == "keep"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--native", action="store_true", help="Linux desktop / Xvfb only")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        smoke(args.package.resolve(), Path(folder).resolve(), args.native)
    result = json.dumps(dict(install=True, upgrade=True, rollback=True, uninstall=True,
                             dataPreserved=True, unsafePathsRejected=True, gtkWindow=args.native,
                             dependenciesChecked=args.native, desktopValidated=args.native), indent=2)
    if args.report:
        args.report.write_text(result + "\n")
    print(result)
