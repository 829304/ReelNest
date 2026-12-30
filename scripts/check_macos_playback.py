"""Check one isolated macOS player residency 'loopback 1' or 'emby 1' combined log."""

import argparse
import re
from pathlib import Path


def rendering(lines):
    """Report sampled texture consumption separately from UI and media clocks."""
    pulls = changes = ns = 0
    rates, startup, backwards, regressions = [], [], [], []
    sizes, displays = [], []
    first_render = first_pull = work = None
    for line in lines:
        if line.startswith("U28 "):
            sample = line.strip()
            if m := re.fullmatch(r"U28 resizeNs=(\d+) width=(\d+) height=(\d+)(?: atNs=(\d+))?", sample):
                elapsed, width, height = map(int, m.groups()[:3])
                at = int(m[4]) if m[4] else None
                sizes.append(dict(width=width, height=height, resizeNs=elapsed, atNs=at))
            elif m := re.fullmatch(r"U28 firstRenderNs=(\d+) workNs=(\d+)", sample):
                first_render, work = map(int, m.groups())
            elif m := re.fullmatch(r"U28 firstPullNs=(\d+)", sample):
                first_pull = int(m[1])
            elif m := re.fullmatch(r"U28 displayTick=(\d+) scaleMilli=(\d+) refreshMilliHz=(\d+)", sample):
                tick, scale, refresh = map(int, m.groups())
                displays.append(dict(tick=tick, scale=scale / 1000, hz=refresh / 1000))
            else:
                raise ValueError("invalid texture or display sample")
        elif line.startswith("U26 pulls="):
            match = re.fullmatch(r"U26 pulls=(\d+) changes=(\d+) ns=(\d+)", line.strip())
            if not match:
                raise ValueError("invalid texture sample")
            count, changed, elapsed = map(int, match.groups())
            if count <= 0 or changed > count or elapsed < 5_000_000_000:
                raise ValueError("invalid texture counters")
            pulls += count
            changes += changed
            ns += elapsed
            rates.append(round(changed * 1e9 / elapsed, 3))
        elif line.startswith("U22 frame="):
            row = {k: int(v) for k, v in re.findall(r"(\w+)=(-?\d+)", line)}
            if not {"frame", "vsyncDeltaUs", "buildUs"} <= row.keys():
                raise ValueError("incomplete UI frame detail")
            if "engineFrame" in row and not {"buildDeltaUs", "rasterDeltaUs", "rasterUs"} <= row.keys():
                raise ValueError("incomplete UI phase detail")
            if row["frame"] <= 10:
                startup.append(row)
            if row["vsyncDeltaUs"] < 0:
                backwards.append((row["frame"], row["vsyncDeltaUs"]))
            if any(row.get(k, 0) < 0 for k in ("vsyncDeltaUs", "buildDeltaUs", "rasterDeltaUs")):
                regressions.append(row)
    peak = max(startup, key=lambda r: r["buildUs"], default=None)
    raster = max((r for r in startup if "rasterUs" in r),
                 key=lambda r: r["rasterUs"], default=None)
    # Only the first ten samples are logged unconditionally. Do not infer
    # missed presentations or combine build and raster on different threads.
    hz = displays[0]["hz"] if displays and displays[0]["tick"] == 0 else 0
    budget = 1e6 / hz if hz > 0 else None
    over = [row["frame"] for row in startup
            if max(row["buildUs"], row["rasterUs"]) > budget] if (
                budget and startup and all("rasterUs" in r for r in startup)) else None
    return dict(firstTenPeak=peak, firstTenRasterPeak=raster,
                initialBudgetUs=budget, startupOverBudget=over,
                resizes=sizes, displays=displays, firstRenderNs=first_render,
                workNs=work, firstPullNs=first_pull,
                timestampRegressions=regressions, backwards=backwards, pulls=pulls, changes=changes,
                sampledNs=ns, changesPerSecond=round(changes * 1e9 / ns, 3) if ns else None,
                intervals=rates)


def require_texture(render, expected):
    """For a fixed-size fixture only. Real window changes may need more resizes."""
    sizes = [f"{row['width']}x{row['height']}" for row in render["resizes"]]
    if sizes != [expected]:
        raise ValueError(f"expected one {expected} texture resize, got {sizes}")
    if render["firstRenderNs"] is None or render["firstPullNs"] is None or not render["changes"]:
        raise ValueError("incomplete texture consumption")


def check(lines, seconds, *, allow_ui_gaps=False, require_pause=False, single_texture=None):
    if not 10 <= seconds <= 600 or seconds % 10:
        raise ValueError("expected 10–600 seconds in 10-second steps")
    samples, media, frames = {}, [], []
    no_timings = {}
    render_lines = []
    pause = {}
    phase = "opening"
    clamps = []
    passed = False
    for line in lines:
        # A pull after resume can include the entire intentional pause.
        if phase != "closing" and line.startswith(("U26 pulls=", "U22 frame=", "U28 ")):
            render_lines.append(line)
        if "Communicating on a dead channel" in line:
            raise ValueError(f"dead channel during {phase}")
        if "Reported frame time is older" in line:
            clamps.append(phase)
        if line.startswith("U16 passed="):
            passed = line.strip() == "U16 passed=true"
        if line.startswith("U16 progress "):
            phase = "closing"
        if line.startswith("U24 "):
            key = line.split()[1]
            if key in pause:
                raise ValueError("duplicate pause sample")
            pause[key] = {k: int(v) for k, v in re.findall(r"(\w+)=(-?\d+)", line)}
            continue
        if line.startswith("U25 noTimings "):
            match = re.fullmatch(
                r"U25 noTimings tick=(\d+) enabled=(true|false) scheduled=(true|false)",
                line.strip(),
            )
            if not match or int(match[1]) in no_timings:
                raise ValueError("invalid UI heartbeat")
            no_timings[int(match[1])] = dict(enabled=match[2] == "true", scheduled=match[3] == "true")
            continue
        if not line.startswith(("U21 ", "U19 frames=")):
            continue
        fields = {k: int(v) for k, v in re.findall(r"(\w+)=(-?\d+)", line)}
        key = line.split()[1]
        if key == "media":
            media.append(fields)
        elif key.startswith("frames="):
            frames.append(fields)
        else:
            if fields["cycle"] != (0 if key == "base" else 1) or key in samples:
                raise ValueError("expected a single playback round")
            samples[key] = fields
            if key == "open":
                phase = "playing"

    steps = list(range(5, seconds + 1, 5))
    expected = ["base", "open", *[f"play{s}" for s in steps], "closed", "idle", "final"]
    if not passed or list(samples) != expected or [m["t"] for m in media] != steps:
        raise ValueError("incomplete playback or process samples")
    ticks = [f["tick"] for f in frames]
    expected_ticks = set(range(1, seconds // 10 + 1))
    if ticks != sorted(set(ticks)) or not set(ticks) <= expected_ticks:
        raise ValueError("invalid UI interval sequence")
    gaps = sorted(expected_ticks.difference(ticks))
    if not set(no_timings).issubset(gaps):
        raise ValueError("conflicting UI heartbeat")
    if gaps and not allow_ui_gaps:
        raise ValueError("missing UI frame interval")
    render = rendering(render_lines)
    if single_texture:
        require_texture(render, single_texture)
    if render["timestampRegressions"]:
        first = render["timestampRegressions"][0]
        deltas = ", ".join(f"{key}={first[key]}" for key in
                           ("vsyncDeltaUs", "buildDeltaUs", "rasterDeltaUs") if key in first)
        raise ValueError(f"non-monotonic UI frame {first['frame']} ({deltas})")
    if any(f["backwards"] or not f["frames"] for f in frames):
        raise ValueError("non-monotonic or empty UI frame interval")
    for a, b in zip(media, media[1:]):
        if b["elapsed"] <= a["elapsed"] or b["position"] <= a["position"]:
            raise ValueError("clock or playback stalled")
    rows = list(samples.values())
    for a, b in zip(rows, rows[1:]):
        if b["uptimeNs"] <= a["uptimeNs"] or b["cpuUs"] < a["cpuUs"]:
            raise ValueError("invalid process time")
        for name in ("energyNj", "gpuRaw", "wakeups"):
            if name in a and name in b and b[name] < a[name]:
                raise ValueError(f"{name} decreased")

    def interval(start, end):
        group = rows[expected.index(start):expected.index(end) + 1]
        dt = group[-1]["uptimeNs"] - group[0]["uptimeNs"]

        def rate(key, scale):
            if any(key not in r for r in group):
                return None
            delta = group[-1][key] - group[0][key]
            if not delta and key in ("energyNj", "gpuRaw"):
                return None
            return round(delta * scale / dt, 3)

        return dict(cpuPercent=rate("cpuUs", 1e5), processMW=rate("energyNj", 1e3),
                    gpuRawPerSec=rate("gpuRaw", 1e9), wakesPerSec=rate("wakeups", 1e9))

    paused = None
    if pause or require_pause:
        if list(pause) != ["paused", "still", "resumed=true"]:
            raise ValueError("incomplete pause / resume probe")
        start, end = pause["paused"], pause["still"]
        dt = end["uptimeNs"] - start["uptimeNs"]
        if dt < 15_000_000_000 or end["position"] != start["position"]:
            raise ValueError("pause too short or position changed")
        if any(end[k] < start[k] for k in ("cpuUs", "updates")):
            raise ValueError("pause counter decreased")
        paused = dict(cpuPercent=round((end["cpuUs"] - start["cpuUs"]) * 1e5 / dt, 4),
                      updates=end["updates"] - start["updates"])
        if "wakeups" in end and "wakeups" in start:
            paused["wakesPerSec"] = round((end["wakeups"] - start["wakeups"]) * 1e9 / dt, 3)

    def frame_summary(group):
        return {k: sum(f[k] for f in group) for k in
                ("frames", "repeat", "buildOver16ms", "rasterOver16ms")}

    def point(t):
        return f"play{t}" if t else "open"

    return {
        "paused": paused,
        "updatesAtEnd": media[-1].get("updates"),
        "play": interval("open", f"play{seconds}"),
        "first60": interval("open", "play60") if seconds >= 60 else None,
        # Non-overlapping complete minutes, excluding startup and shutdown.
        "minutes": [interval(point(t - 60), point(t)) for t in range(60, seconds + 1, 60)],
        "idle": interval("idle", "final"),
        "maxDriftMs": max(abs(m["drift"]) for m in media),
        "buffers": max(m["buffers"] for m in media),
        "clampPhases": clamps,
        "ui": frame_summary(frames),
        "missingUITicks": gaps,
        "noTimings": no_timings,
        "rendering": render,
        "first10UI": frame_summary([f for f in frames if f["tick"] == 1]),
        "laterUI": frame_summary([f for f in frames if f["tick"] > 1]),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("seconds", type=int)
    parser.add_argument("--single-texture", metavar="WIDTHxHEIGHT",
                        help="Require exactly one resize and active texture consumption in a fixed viewport")
    parser.add_argument("--allow-ui-gaps", action="store_true",
                        help="Report playback separately when UI intervals are missing")
    parser.add_argument("--require-pause", action="store_true",
                        help="Require the 15-second pause and verified resume")
    args = parser.parse_args()
    with args.log.open(errors="replace") as log:
        print(check(log, args.seconds, allow_ui_gaps=args.allow_ui_gaps,
                    require_pause=args.require_pause, single_texture=args.single_texture))
