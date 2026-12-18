#!/usr/bin/env python3
"""Summarize one native replay. Use fresh directories for each comparison.

  env -u SHARDS_ONLINE_URL build/macosx/Shards-test --out run --tour --touch --profile -ShardsLanguage zh
  python3 scripts/profile.py run/frames.csv > run/summary.json

--profile retains the simulation step and named shot markers, skipping image
readback and recording. For matches, pass --profile to each loopback client
and compare the same seat and phases. Include the cold start in each run.
"""
import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path


TIMES = ("host_frame_us", "begin_us", "update_us", "submit_us")
PAYLOAD = ("scene_vertices", "ui_vertices", "vertex_bytes")


def distribution(values):
    """Nearest-rank percentiles, also defined for a one-frame phase."""
    ordered = sorted(values)
    return {key: ordered[(p * len(ordered) - 1) // 100]
            for key, p in (("p50", 50), ("p95", 95), ("p99", 99), ("max", 100))}


def stats(rows):
    return {
        "frames": len(rows),
        "over_60hz_budget": sum(r["host_frame_us"] * 60 > 1_000_000 for r in rows),
        "over_30hz_budget": sum(r["host_frame_us"] * 30 > 1_000_000 for r in rows),
        **{k.replace("_us", "_ms"): distribution(r[k] / 1000 for r in rows) for k in TIMES},
        **{k: distribution(r[k] for r in rows) for k in PAYLOAD},
    }


def summarize(stream):
    rows = []
    phases, markers = defaultdict(list), defaultdict(list)
    for i, row in enumerate(csv.DictReader(stream)):
        for key in ("frame", "simulation_hz", "peak_rss_bytes", *TIMES, *PAYLOAD):
            row[key] = int(row[key])
            if row[key] < 0:
                raise ValueError(f"Negative {key} in frame {i}")
        if row["frame"] != i or not row["phase"] or row["marker"] is None:
            raise ValueError(f"Missing or invalid frame {i}")
        if not row["simulation_hz"] or (rows and row["simulation_hz"] != rows[0]["simulation_hz"]):
            raise ValueError(f"Invalid simulation step in frame {i}")
        rows.append(row)
        phases[row["phase"]].append(row)
        if row["marker"]:
            markers[row["marker"]].append(i)
    if not rows:
        raise ValueError("Empty profile")
    return {
        "timing": "Host elapsed from vk_begin through vk_frame, including waits. GPU duration and display cadence are unmeasured.",
        "simulation_hz": rows[0]["simulation_hz"],
        "peak_rss_bytes": max(r["peak_rss_bytes"] for r in rows),
        "overall": stats(rows),
        "phases": {k: stats(v) for k, v in phases.items()},
        "slowest_frames": [r["frame"] for r in sorted(rows, key=lambda r: -r["host_frame_us"])[:5]],
        "markers": markers,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("frames_csv", type=Path)
    args = parser.parse_args()
    try:
        with args.frames_csv.open(newline="") as stream:
            print(json.dumps(summarize(stream), indent=2))
    except (OSError, KeyError, TypeError, ValueError, csv.Error) as error:
        parser.error(f"Invalid frame data ({error})")
