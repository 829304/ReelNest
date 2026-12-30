"""Validate one isolated REELNEST_STARTUP_COMPARE run with the texture probe."""

import argparse
import re
from pathlib import Path


def check_startup(lines):
    events = [line.strip()[4:] for line in lines if line.startswith("U94 ")]
    if events.count("passed") != 1 or events[-1] != "passed" or any(
        line.startswith(("failed=", "openFailed=", "stage=")) for line in events
    ):
        raise ValueError("incomplete or failed playback run")
    starts = [i for i, line in enumerate(events) if line.startswith("begin=")]
    if len(starts) != 4:
        raise ValueError("expected four independent opens")
    result = []
    resume_point = None
    for n, (i, j) in enumerate(zip(starts, starts[1:] + [len(events)]), 1):
        resume = n in (2, 3)
        if events[i] != f"begin={n} resume={str(resume).lower()}":
            raise ValueError("unexpected playback order")

        def sample(key):
            values = [line for line in events[i:j] if line.startswith(key + "=")]
            if len(values) != 1:
                raise ValueError(f"expected one {key} in round {n}")
            return values[0].split("=", 1)[1]

        click, window, pull, checkpoint = [
            int(sample(key)) for key in ("clickUs", "windowUs", "pullUs", "checkpointMs")
        ]
        record = re.fullmatch(r"(\d+) savedMs=(\d+) resumedMs=(\d+)", sample("round"))
        if not record or int(record[1]) != n or min(window, pull) < click:
            raise ValueError(f"inconsistent timing or record in round {n}")
        saved, actual = int(record[2]), int(record[3])
        if resume:
            if saved <= 10000 or resume_point not in (None, saved):
                raise ValueError("inconsistent resume point")
            resume_point = saved
        elif saved:
            raise ValueError("expected playback from beginning")
        if abs(actual - (saved - 5000 if resume else 0)) > 1000 or checkpoint <= saved + 3000:
            raise ValueError(f"position or checkpoint mismatch in round {n}")
        result.append(dict(round=n, resume=resume, windowMs=(window-click)/1000,
                           firstPullMs=(pull-click)/1000))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    with parser.parse_args().log.open(errors="replace") as log:
        for row in check_startup(log):
            print(row)
