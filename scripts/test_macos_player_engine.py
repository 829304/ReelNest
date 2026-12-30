"""SwiftPM staging checks; no Xcode or network required."""
from pathlib import Path
import tempfile
import unittest

from macos_player_engine import ORIGINAL, PLUGIN, stage


class PlayerEngineStageTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        packages = self.root / "macos/Flutter/ephemeral/Packages"
        self.manifest = packages / "FlutterGeneratedPluginSwiftPackage/Package.swift"
        self.manifest.parent.mkdir(parents=True)
        self.manifest.write_text('.package(name: "desktop_multi_window", '
                                 'path: "../.packages/desktop_multi_window-0.3.1")')
        link = packages / ".packages/desktop_multi_window-0.3.1"
        link.parent.mkdir()
        package = self.root / "cache"
        relative = Path("Sources") / PLUGIN / "FlutterMultiWindowPlugin.swift"
        self.original = package / relative
        self.original.parent.mkdir(parents=True)
        self.original.write_text(ORIGINAL)
        (package / "Package.swift").write_text("fixture")
        link.symlink_to(package, target_is_directory=True)
        self.adapter = self.root / "macos/PlayerEngine.swift"
        self.adapter.write_text("adapter")
        self.output = packages / "ReelNestPlayer" / PLUGIN / relative

    def test_rebuild_updates_only_generated_copy(self):
        stage(self.root)
        self.adapter.write_text("updated")
        stage(self.root)
        self.assertEqual(self.original.read_text(), ORIGINAL)
        self.assertIn("ReelNestPlayerEngine", self.output.read_text())
        self.assertIn("allowHeadlessExecution: false", self.output.read_text())
        self.assertIn("../ReelNestPlayer/", self.manifest.read_text())
        self.assertEqual(self.output.with_name("PlayerEngine.swift").read_text(), "updated")

    def test_changed_constructor_fails_before_switching_package(self):
        for code in ("", ORIGINAL + ORIGINAL):
            self.original.write_text(code)
            with self.assertRaises(RuntimeError):
                stage(self.root)
            self.assertIn("../.packages/", self.manifest.read_text())

    def test_reject_output_link_to_cache(self):
        self.output.parent.mkdir(parents=True)
        self.output.symlink_to(self.original)
        with self.assertRaises(RuntimeError):
            stage(self.root)
        self.assertEqual(self.original.read_text(), ORIGINAL)


if __name__ == "__main__":
    unittest.main()
