import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from macos_texture_probe import ORIGINAL, stage


class TextureProbeTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="reelnest-u1126.")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.src = self.root / "media_kit_video-2.0.1/macos/Classes/plugin/common/SafeResizableTexture.swift"
        self.page = self.root / "lib/features/playback/presentation/video_player_page.dart"
        for file in (self.src, self.page):
            file.parent.mkdir(parents=True)
        self.source = ("      return child.resize(size)\n"
                       "      return child.render(size)\n"
                       "  public func copyPixelBuffer()\n" + ORIGINAL)
        self.src.write_text(self.source)
        self.page.write_text("if (!(_hideTimer?.isActive ?? false)) {")
        temp = patch("macos_texture_probe.TEMP", self.root.parent)
        temp.start()
        self.addCleanup(temp.stop)

    def test_only_one_application(self):
        stage(self.root)
        self.assertIn("counterLock", self.src.read_text())
        self.assertIn("firstPullNs=", self.src.read_text())
        self.assertIn("U94 pullUs=", self.src.read_text())
        self.assertIn("firstRenderNs=", self.src.read_text())
        self.assertIn("resizeNs=", self.src.read_text())
        self.assertIn("PIN_CONTROLS", self.page.read_text())
        with self.assertRaises(ValueError):
            stage(self.root)

    def test_check_both_inputs_before_writing(self):
        self.page.write_text("changed")
        with self.assertRaises(ValueError):
            stage(self.root)
        self.assertEqual(self.src.read_text(), self.source)

    def test_shared_source_rejected(self):
        shared = self.root / "shared"
        os.link(self.src, shared)
        with self.assertRaises(ValueError):
            stage(self.root)
        self.assertEqual(shared.read_text(), self.source)
