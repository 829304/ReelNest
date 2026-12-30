"""Instrument only an isolated media_kit_video copy for macOS Release checks."""

from pathlib import Path
import sys

TEMP = Path("/private/tmp")

ORIGINAL = """    return child.copyPixelBuffer()
  }"""

PROBE = r"""    let result = child.copyPixelBuffer()
    if let pixel = result {
      recordPull(pixel.toOpaque())
    }
    return result
  }

  // Never acquire the render/resize lock on the Flutter raster thread.
  private let counterLock = NSLock()
  private var previous: UnsafeMutableRawPointer?
  private var start: UInt64 = 0
  private var pulls = 0
  private var changes = 0

  private func recordPull(_ token: UnsafeMutableRawPointer) {
    counterLock.lock()
    let now = DispatchTime.now().uptimeNanoseconds
    let first = start == 0
    if first { start = now }
    pulls += 1
    if previous != token { changes += 1 }
    previous = token
    let elapsed = now - start
    let sample = (pulls, changes)
    if elapsed >= 5_000_000_000 {
      start = now
      pulls = 0
      changes = 0
    }
    counterLock.unlock()
    if first {
      // The detail button and native texture live in different isolates.
      // Use the same wall clock as the isolated U94 click event.
      print("U94 pullUs=\(Int64(Date().timeIntervalSince1970 * 1000000))")
      print("U28 firstPullNs=\(now - created)")
      fflush(stdout)
    }
    if elapsed >= 5_000_000_000 {
      print("U26 pulls=\(sample.0) changes=\(sample.1) ns=\(elapsed)")
    }
  }"""

FIRST_RENDER = r"""      if rendered { return child.render(size) }
      let before = DispatchTime.now().uptimeNanoseconds
      child.render(size)
      let after = DispatchTime.now().uptimeNanoseconds
      rendered = true
      print("U28 firstRenderNs=\(after - created) workNs=\(after - before)")"""

RESIZE = r"""      let before = DispatchTime.now().uptimeNanoseconds
      child.resize(size)
      let after = DispatchTime.now().uptimeNanoseconds
      print("U28 resizeNs=\(after - before) width=\(Int(size.width)) height=\(Int(size.height)) atNs=\(after - created)")"""


def checked_source(client, relative, marker):
    src = client / relative
    if src.resolve(strict=True) != src or src.stat().st_nlink != 1:
        raise ValueError("Unsafe shared source path")
    code = src.read_text()
    if code.count(marker) != 1:
        raise ValueError("Expected an unmodified source. Review probe compatibility.")
    return src, code


def stage(client):
    client = client.resolve(strict=True)
    if not client.name.startswith("reelnest-u11") or client.parent != TEMP:
        raise ValueError("Requires a temporary playback test project")
    src, code = checked_source(
        client, "media_kit_video-2.0.1/macos/Classes/plugin/common/SafeResizableTexture.swift",
        ORIGINAL,
    )
    # The non-interactive control arm only skips the playback-start timer.
    timer = "!(_hideTimer?.isActive ?? false)) {"
    page, dart = checked_source(
        client, "lib/features/playback/presentation/video_player_page.dart", timer,
    )
    condition = "!(_hideTimer?.isActive ?? false) && probe.Platform.environment['PIN_CONTROLS'] != '1') {"
    for marker, replacement in [
        ("      return child.render(size)", FIRST_RENDER),
        ("      return child.resize(size)", RESIZE),
        ("  public func copyPixelBuffer()", """  private let created = DispatchTime.now().uptimeNanoseconds
  private var rendered = false
  public func copyPixelBuffer()"""),
    ]:
        if code.count(marker) != 1:
            raise ValueError("Review media_kit_video texture lifecycle before staging")
        code = code.replace(marker, replacement)
    src.write_text(code.replace(ORIGINAL, PROBE))
    page.write_text("import 'dart:io' as probe;\n" + dart.replace(timer, condition))


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
