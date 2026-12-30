import unittest

from check_macos_playback import check, rendering, require_texture


class RenderingTest(unittest.TestCase):
    def test_startup_budget_uses_initial_refresh_rate(self):
        frame = "U22 frame=1 vsyncDeltaUs=0 buildUs=9000 rasterUs=14000"
        for hz, expected in [(75000, [1]), (60000, []), (0, None)]:
            report = rendering([f"U28 displayTick=0 scaleMilli=1000 refreshMilliHz={hz}", frame])
            self.assertEqual(report["startupOverBudget"], expected)
        self.assertIsNone(rendering([frame])["startupOverBudget"])

    def test_fixed_window_requires_single_consumed_texture(self):
        events = ["U28 resizeNs=10 width=1120 height=630 atNs=20",
                  "U28 firstRenderNs=42 workNs=15", "U28 firstPullNs=80",
                  "U26 pulls=121 changes=120 ns=5000000000"]
        require_texture(rendering(events), "1120x630")
        for invalid in [events + events[:1], events[1:], events[:-1],
                        events[:1] + events[2:], events[:2] + events[3:],
                        ["U28 resizeNs=10 width=1280 height=720"] + events[1:]]:
            with self.assertRaises(ValueError):
                require_texture(rendering(invalid), "1120x630")

    def test_texture_and_display_samples(self):
        report = rendering([
            "U28 displayTick=0 scaleMilli=1000 refreshMilliHz=59940",
            "U28 resizeNs=23 width=1280 height=720",
            "U28 firstRenderNs=90 workNs=30",
            "U28 firstPullNs=105",
            "U28 resizeNs=19 width=2240 height=1260 atNs=130",
            "U28 displayTick=1 scaleMilli=2000 refreshMilliHz=120000",
        ])
        self.assertEqual([s["hz"] for s in report["displays"]], [59.94, 120])
        self.assertEqual([s["atNs"] for s in report["resizes"]], [None, 130])
        self.assertEqual(report["firstPullNs"], 105)
        self.assertEqual(report["firstRenderNs"], 90)
        self.assertEqual(report["workNs"], 30)
        self.assertIsNone(rendering([])["firstPullNs"])
        with self.assertRaises(ValueError):
            rendering(["U28 resizeNs=20 width=1280"])

    def test_independent_startup_peaks_and_clock_domains(self):
        report = rendering([
            "U22 frame=2 engineFrame=4 vsyncDeltaUs=-100 buildDeltaUs=20 rasterDeltaUs=30 buildUs=50 rasterUs=80",
            "U22 frame=3 engineFrame=5 vsyncDeltaUs=50 buildDeltaUs=40 rasterDeltaUs=60 buildUs=90 rasterUs=20",
        ])
        self.assertEqual(report["firstTenPeak"]["frame"], 3)
        self.assertEqual(report["firstTenRasterPeak"]["frame"], 2)
        self.assertEqual(report["timestampRegressions"][0]["engineFrame"], 4)

    def test_weighted_rate_and_duplicate_texture(self):
        report = rendering(["U26 pulls=121 changes=120 ns=5000000000",
                            "U26 pulls=240 changes=210 ns=10000000000"])
        self.assertEqual(report["changesPerSecond"], 22)
        self.assertEqual(report["intervals"], [24, 21])
        self.assertEqual(report["pulls"], 361)
        self.assertIsNone(rendering([])["changesPerSecond"])

    def test_frame_peak_excludes_later_outliers(self):
        result = rendering(["U22 frame=2 vsyncDeltaUs=-120 buildUs=10",
                            "U22 frame=6 vsyncDeltaUs=10 buildUs=24000",
                            "U22 frame=12 vsyncDeltaUs=20 buildUs=32000"])
        self.assertEqual(result["firstTenPeak"]["frame"], 6)
        self.assertEqual(result["backwards"], [(2, -120)])

    def test_invalid_samples(self):
        with self.assertRaisesRegex(ValueError, "phase detail"):
            rendering(["U22 frame=1 engineFrame=7 vsyncDeltaUs=0 buildUs=50"])
        for line in ["U26 pulls=3 changes=4 ns=5000000000",
                     "U26 pulls=1 changes=1 ns=0", "U26 pulls=0"]:
            with self.assertRaises(ValueError):
                rendering([line])


class PlaybackLogTest(unittest.TestCase):
    def test_phase_regression_is_not_a_missing_interval(self):
        for phase in ("vsyncDeltaUs", "buildDeltaUs", "rasterDeltaUs"):
            row = dict(vsyncDeltaUs=2, buildDeltaUs=3, rasterDeltaUs=4)
            row[phase] = -1
            line = "U22 frame=2 buildUs=5 " + " ".join(f"{k}={v}" for k, v in row.items())
            with self.assertRaisesRegex(ValueError, f"non-monotonic.*{phase}=-1"):
                check([line, *self.lines], 10, allow_ui_gaps=True)

    def test_resume_pull_excludes_the_pause_from_active_rates(self):
        self.lines.insert(4, "U26 pulls=120 changes=120 ns=5000000000")
        self.lines.append("U26 pulls=2 changes=2 ns=17000000000")
        result = check(self.lines, 10)
        self.assertEqual(result["rendering"]["intervals"], [24])

    def setUp(self):
        self.lines = [
            "U21 base cycle=0 uptimeNs=1 cpuUs=0",
            "U21 open cycle=1 uptimeNs=1000000000 cpuUs=100",
            "U21 media t=5 elapsed=5000 position=6000 drift=0 buffers=0",
            "U21 play5 cycle=1 uptimeNs=6000000000 cpuUs=500100",
            "U19 frames=250 tick=1 repeat=0 backwards=0 buildOver16ms=1 rasterOver16ms=0",
            "U21 media t=10 elapsed=10000 position=11000 drift=0 buffers=0",
            "U21 play10 cycle=1 uptimeNs=11000000000 cpuUs=1000100",
            "U16 progress cycle=1",
            "U21 closed cycle=1 uptimeNs=12000000000 cpuUs=1000100",
            "U21 idle cycle=1 uptimeNs=20000000000 cpuUs=1000100",
            "U21 final cycle=1 uptimeNs=32000000000 cpuUs=1000100",
            "U16 passed=true",
        ]

    def test_process_rates_and_unsupported_counters(self):
        data = check(self.lines, 10)
        self.assertEqual(data["play"]["cpuPercent"], 10)
        self.assertIsNone(data["play"]["processMW"])
        self.assertIsNone(data["play"]["gpuRawPerSec"])
        self.assertEqual(data["idle"]["cpuPercent"], 0)

    def test_process_energy_and_zero_gpu_counter(self):
        lines = [line + f" gpuRaw=0 energyNj={i * 100000000}" if "cpuUs=" in line else line
                 for i, line in enumerate(self.lines)]
        data = check(lines, 10)
        self.assertIsNone(data["play"]["gpuRawPerSec"])
        self.assertEqual(data["play"]["processMW"], 50)
        self.assertEqual(data["first10UI"]["buildOver16ms"], 1)
        self.assertEqual(data["laterUI"]["frames"], 0)
        self.assertEqual(data["minutes"], [])

    def test_media_only_keeps_ui_gaps_explicit(self):
        del self.lines[4]
        data = check(self.lines, 10, allow_ui_gaps=True)
        self.assertEqual(data["missingUITicks"], [1])
        self.assertEqual(data["ui"]["frames"], 0)
        del self.lines[2]
        with self.assertRaises(ValueError):
            check(self.lines, 10, allow_ui_gaps=True)

    def test_heartbeat_does_not_substitute_for_frame_timings(self):
        heartbeat = "U25 noTimings tick=1 enabled=true scheduled=false"
        with self.assertRaises(ValueError):
            check(self.lines + [heartbeat], 10, allow_ui_gaps=True)
        self.lines[4] = heartbeat
        with self.assertRaises(ValueError):
            check(self.lines, 10)
        data = check(self.lines, 10, allow_ui_gaps=True)
        self.assertEqual(data["missingUITicks"], [1])
        self.assertEqual(data["noTimings"], {1: dict(enabled=True, scheduled=False)})
        with self.assertRaises(ValueError):
            check(self.lines + [heartbeat], 10, allow_ui_gaps=True)

    def test_missing_intervals(self):
        for index in (2, 3, 4, 10, 11):
            with self.subTest(index=index), self.assertRaises(ValueError):
                check(self.lines[:index] + self.lines[index + 1:], 10)

    def test_broken_series(self):
        for old, new in [("position=11000", "position=6000"), ("backwards=0", "backwards=1"),
                         ("cpuUs=500100", "cpuUs=5"), ("passed=true", "passed=false")]:
            with self.subTest(old=old), self.assertRaises(ValueError):
                check([s.replace(old, new) for s in self.lines], 10)

    def test_media_only_still_rejects_timestamp_reversal(self):
        with self.assertRaisesRegex(ValueError, "non-monotonic"):
            check([line.replace("backwards=0", "backwards=1") for line in self.lines],
                  10, allow_ui_gaps=True)

    def test_pause_is_optional_and_must_complete_when_requested(self):
        self.assertIsNone(check(self.lines, 10)["paused"])
        with self.assertRaises(ValueError):
            check(self.lines, 10, require_pause=True)
        probe = ["U24 paused position=1000 updates=4 cpuUs=100 uptimeNs=500",
                 "U24 still position=1000 updates=4 cpuUs=15100 uptimeNs=15000000500",
                 "U24 resumed=true"]
        self.lines[8:8] = probe
        data = check(self.lines, 10, require_pause=True)
        self.assertEqual(data["paused"], {"cpuPercent": 0.1, "updates": 0})
        for old, new in [("position=1000", "position=1200"), ("updates=4", "updates=2"),
                         ("15000000500", "500")]:
            bad = self.lines.copy()
            bad[9] = bad[9].replace(old, new)
            with self.assertRaises(ValueError):
                check(bad, 10)
        self.lines.remove(probe[-1])
        with self.assertRaises(ValueError):
            check(self.lines, 10)

    def test_diagnostics(self):
        self.lines.insert(8, "Reported frame time is older than the last one")
        self.assertEqual(check(self.lines, 10)["clampPhases"], ["closing"])
        with self.assertRaises(ValueError):
            check(self.lines + ["Communicating on a dead channel"], 10)
