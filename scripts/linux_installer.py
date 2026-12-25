"""ReelNest Linux x86_64 per-user installer. Packaged as a Python zipapp."""
import argparse
import ctypes
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import shutil
import sys
import tarfile
import tempfile
import zipfile

APP_ID = "io.github.user829304.reelnest"
MARK = ".reelnest-install.json"
PAYLOAD_HASH = "@PAYLOAD_SHA256@"
DEFAULT = Path.home() / ".local/opt"


def dependencies():
    if sys.platform != "linux" or platform.machine() != "x86_64":
        return ["Linux x86_64"]
    missing = []
    for names in (("libgtk-3.so.0",), ("libsecret-1.so.0",), ("libstdc++.so.6",),
                  ("libmpv.so.2", "libmpv.so.1")):
        for name in names:
            try:
                ctypes.CDLL(name)
                break
            except OSError:
                pass
        else:
            missing.append(" / ".join(names))
    return missing + [name for name in ("ffmpeg", "mpv") if not shutil.which(name)]


def extract(payload, root):
    if hashlib.sha256(payload).hexdigest() != PAYLOAD_HASH:
        raise ValueError("安装包校验失败，请重新下载。")
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:gz") as archive:
        for member in archive:
            rel = Path(member.name)
            if (not rel.parts or rel.parts[0] not in ("reelnest", "data", "lib")
                    or ".." in rel.parts or not (member.isdir() or member.isfile())):
                raise ValueError(f"安装包包含异常路径或链接 {rel}")
            dest = root / rel
            if member.isdir():
                dest.mkdir(parents=True, exist_ok=True)
            else:
                dest.parent.mkdir(parents=True, exist_ok=True)
                with archive.extractfile(member) as src, dest.open("xb") as out:
                    shutil.copyfileobj(src, out)
                dest.chmod(0o755 if rel.name == "reelnest" else 0o644)
    for name in ("reelnest", "lib/libapp.so"):
        with (root / name).open("rb") as source:
            header = source.read(20)
        if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\x3e\x00":
            raise ValueError(f"需要 Linux x86_64 文件 {name}")
    if not (root / "data/reelnest.png").is_file():
        raise ValueError("缺少应用图标。")


def inventory(root):
    files = {}
    for item in root.rglob("*"):
        if item.is_symlink() or not (item.is_file() or item.is_dir()):
            raise ValueError(f"发现非安装文件 {item}")
        if item != root / MARK:
            files[str(item.relative_to(root))] = (
                hashlib.sha256(item.read_bytes()).hexdigest() if item.is_file() else None)
    return {"id": APP_ID, "files": files}


def desktop(root):
    return (f"[Desktop Entry]\nType=Application\nName=ReelNest\n"
            f'Exec="{root}/reelnest"\nIcon={root}/data/reelnest.png\n'
            "Terminal=false\nCategories=AudioVideo;Player;\n")


def change(parent, payload):
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    if not data.is_absolute():
        raise ValueError("应用菜单目录无效。")
    menu = data / "applications"
    menu.mkdir(parents=True, exist_ok=True)
    fd = os.open(menu, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return transaction(parent, payload, menu)
    finally:
        os.close(fd)


def transaction(parent, payload, menu):
    """None requests uninstall. Only replace an intact, installer-owned tree."""
    parent = Path(parent).expanduser()
    if not parent.is_absolute() or parent.is_symlink():
        raise ValueError("请选择绝对路径，不能使用符号链接作为安装目录。")
    root = parent.resolve() / "ReelNest"
    if any(c in str(root) for c in '\n\r\t"\\$%\x60'):
        raise ValueError("目录包含应用菜单不支持的字符。")
    if root in menu.resolve().parents or root == menu.resolve():
        raise ValueError("应用菜单目录无效。")
    entry = menu / (APP_ID + ".desktop")
    if root.is_symlink() or entry.is_symlink():
        raise ValueError("目标或菜单入口为符号链接，已停止。")
    exists = root.exists()
    if exists:
        mark = root / MARK
        if (mark.is_symlink() or not mark.is_file()
                or json.loads(mark.read_text(encoding="utf-8")) != inventory(root)):
            raise ValueError("目录不是完整的 ReelNest 安装，或包含额外文件。请先备份并检查。")
        for link in Path("/proc").glob("[0-9]*/exe"):
            try:
                active = os.readlink(link)
            except OSError:
                continue
            if active == str(root / "reelnest"):
                raise ValueError("请先退出 ReelNest。")
    elif payload is None:
        raise ValueError("此位置没有可卸载的 ReelNest。")
    if entry.exists() and (not exists or entry.read_text(encoding="utf-8") != desktop(root)):
        raise ValueError("已有其他安装或自定义菜单入口，已保留原文件。")

    root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root.parent) as tmp:
        new = Path(tmp) / "new"
        old = Path(tmp + ".backup")
        if payload is not None:
            new.mkdir()
            extract(payload, new)
            (new / MARK).write_text(json.dumps(inventory(new)), encoding="utf-8")
        if exists:
            root.rename(old)
        moved = False
        try:
            if payload is None:
                entry.unlink(missing_ok=True)
            else:
                new.rename(root)
                moved = True
                write_entry(entry, root)
        except BaseException:
            if moved:
                root.rename(new)
            if exists:
                old.rename(root)
            raise
        if exists:
            shutil.rmtree(old)
    return root


def write_entry(entry, root):
    with tempfile.TemporaryDirectory(dir=entry.parent) as tmp:
        draft = Path(tmp) / entry.name
        draft.write_text(desktop(root), encoding="utf-8")
        draft.chmod(0o644)
        draft.replace(entry)


def wizard(parent, payload, missing, smoke=False):
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk, Gdk, GdkPixbuf, GLib
    except (ImportError, ValueError) as error:
        raise ValueError("图形向导需要 PyGObject 和 GTK 3。命令行安装请使用 --install。") from error
    if Gdk.Display.get_default() is None:
        raise ValueError("未找到图形桌面。命令行安装请使用 --install。")
    win = Gtk.Window(title="安装 ReelNest")
    win.set_default_size(580, 400)
    win.set_position(Gtk.WindowPosition.CENTER)
    css = Gtk.CssProvider()
    css.load_from_data(b"""
    #setup { background: linear-gradient(135deg, #18162e, #112540); }
    #setup label { color: #edf0ff; }
    #setup .heading { font-size: 26px; font-weight: bold; }
    #setup .muted { color: #bdc6df; }
    #setup button, #setup entry { background: #293550; color: white;
      border: 1px solid #495475; border-radius: 9px; padding: 9px 14px; }
    #setup button:hover { background: #405176; }
    #setup button.primary { background: #6655db; }
    #setup button.primary:hover { background: #7866ed; }
    #setup button:disabled { opacity: 0.55; }
    """)
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css, 600)
    win.set_name("setup")
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16, margin=32)
    win.add(box)
    header = Gtk.Box(spacing=16)
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:gz") as archive:
        icon = archive.extractfile("data/reelnest.png").read()
    loader = GdkPixbuf.PixbufLoader.new_with_type("png")
    loader.set_size(64, 64)
    loader.write(icon)
    loader.close()
    win.set_icon(loader.get_pixbuf())
    header.add(Gtk.Image.new_from_pixbuf(loader.get_pixbuf()))
    title = Gtk.Label(label="安装 ReelNest")
    title.get_style_context().add_class("heading")
    header.add(title)
    box.add(header)
    hint = Gtk.Label(label="Linux  ·  x86_64     /     仅当前用户     /     自动创建应用菜单入口", xalign=0)
    hint.get_style_context().add_class("muted")
    box.add(hint)
    box.add(Gtk.Label(label="安装位置", xalign=0))
    row = Gtk.Box(spacing=10)
    path = Gtk.Entry(editable=False, hexpand=True)
    path.set_text(str(parent / "ReelNest"))
    browse = Gtk.Button(label="选择目录…")
    row.add(path)
    row.add(browse)
    box.add(row)
    status = Gtk.Label(xalign=0, wrap=True, max_width_chars=54, vexpand=True)
    status.set_text("请先安装或检查 " + "、".join(missing) if missing else
                    "系统依赖已就绪。覆盖升级前请退出 ReelNest，媒体库和设置会保留。")
    box.add(status)
    action = Gtk.Button(label="开始安装")
    action.get_style_context().add_class("primary")
    action.set_sensitive(not missing)
    box.add(action)

    def choose(_):
        dialog = Gtk.FileChooserDialog(title="选择父目录", transient_for=win,
                                       action=Gtk.FileChooserAction.SELECT_FOLDER)
        dialog.add_buttons("取消", Gtk.ResponseType.CANCEL, "选择", Gtk.ResponseType.OK)
        if dialog.run() == Gtk.ResponseType.OK:
            path.set_text(str(Path(dialog.get_filename()) / "ReelNest"))
        dialog.destroy()

    completed = False

    def install():
        nonlocal completed
        try:
            change(Path(path.get_text()).parent, payload)
        except (OSError, ValueError, tarfile.TarError) as error:
            status.set_text(str(error))
            if smoke:
                win.destroy()
            browse.set_sensitive(True)
            action.set_sensitive(True)
            return False
        completed = True
        title.set_text("安装完成")
        status.set_text("从应用菜单打开 ReelNest，即可开始使用。")
        action.set_label("完成")
        action.disconnect(handler)
        action.connect("clicked", lambda _: win.destroy())
        if smoke:
            GLib.idle_add(action.clicked)
        action.set_sensitive(True)
        return False

    def start(_):
        action.set_sensitive(False)
        browse.set_sensitive(False)
        status.set_text("正在校验并安装应用…")
        GLib.timeout_add(80, install)

    win.connect("delete-event", lambda *_: not browse.get_sensitive() and not completed)
    handler = action.connect("clicked", start)
    browse.connect("clicked", choose)
    win.connect("destroy", lambda _: Gtk.main_quit())
    win.show_all()
    if smoke:
        GLib.idle_add(action.clicked)
        GLib.timeout_add_seconds(30, lambda: win.destroy())
    Gtk.main()
    if smoke and not completed:
        raise RuntimeError("GTK installation failed: " + status.get_text())


def main():
    parser = argparse.ArgumentParser(description="ReelNest Linux 安装向导")
    parser.add_argument("--prefix", type=Path, default=DEFAULT, help="安装父目录")
    mode = parser.add_mutually_exclusive_group()
    for name in ("install", "uninstall", "check"):
        mode.add_argument("--" + name, action="store_true")
    args = parser.parse_args()
    if sys.platform != "linux" or os.geteuid() == 0:
        raise ValueError("请使用 Linux 普通用户运行，无需 sudo。")
    if args.uninstall:
        print("已卸载应用，保留用户数据", change(args.prefix, None))
        return
    missing = dependencies()
    if args.check or args.install:
        if missing:
            raise ValueError("缺少系统依赖 " + "、".join(missing))
        if args.check:
            print("系统依赖已就绪")
            return
    with zipfile.ZipFile(sys.argv[0]) as package:
        payload = package.read("release.tar.gz")
    if hashlib.sha256(payload).hexdigest() != PAYLOAD_HASH:
        raise ValueError("安装包校验失败，请重新下载。")
    if args.install:
        print("已安装", change(args.prefix, payload))
    else:
        wizard(args.prefix.expanduser(), payload, missing)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, tarfile.TarError, zipfile.BadZipFile) as error:
        sys.exit(str(error))
