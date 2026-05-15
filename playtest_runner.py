#!/usr/bin/env python3
"""
playtest_runner.py — Autonomous playtest loop for Dungeon Sprint.
Runs entirely in Python — no Roblox Studio or HTTP required.

Usage:
    python playtest_runner.py

Reads Config.luau, simulates 5 player archetypes using the same math as
PlaytestHarness.luau, adjusts Config.luau between iterations, and writes
playtest_report.md + playtest_results.json when done.
"""
from __future__ import annotations

import json
import math
import random
import re
import difflib
import datetime
from pathlib import Path
from typing import Any, Union

# ─── Paths ────────────────────────────────────────────────────────────────────

ROOT        = Path(__file__).parent
CONFIG_PATH = ROOT / "src" / "shared" / "Config.luau"
RESULTS_PATH = ROOT / "playtest_results.json"
REPORT_PATH  = ROOT / "playtest_report.md"

# ─── Balance targets (mirrors BalanceConfig.luau) ─────────────────────────────

TARGETS = {
    "completion_time_min": 60,   # seconds
    "completion_time_max": 120,
    "death_rate_min": 0.20,
    "death_rate_max": 0.40,
    "currency_min": 8,
    "currency_max": 40,
    "fps_floor": 45,
}

MAX_ITERATIONS   = 10
SIMS_PER_ARCHETYPE = 30

SHRINK_RATE_STEP = 0.15
SHRINK_RATE_BOUNDS = (0.2, 4.0)
ROOM_COUNT_STEP  = 1
ROOM_COUNT_BOUNDS = (3, 14)

# ─── Simulation constants (mirror PlaytestHarness.luau) ───────────────────────

CORRIDOR_LENGTH  = 10    # studs between rooms
PARTS_PER_ROOM   = 14
PARTS_PER_CORRIDOR = 5
BASE_FPS         = 60
FPS_PART_PENALTY = 0.35

ARCHETYPES = [
    dict(name="explorer",       speed=12, explore=0.85, combat=1.0, idle_chance=0.10, idle_dur=4,  coins=5),
    dict(name="speedrunner",    speed=22, explore=0.00, combat=0,   idle_chance=0.00, idle_dur=0,  coins=1),
    dict(name="idler",          speed=8,  explore=0.25, combat=0,   idle_chance=0.50, idle_dur=12, coins=2),
    dict(name="combat_focused", speed=14, explore=0.40, combat=7,   idle_chance=0.00, idle_dur=0,  coins=3),
    dict(name="economy_focused",speed=10, explore=1.00, combat=2,   idle_chance=0.20, idle_dur=6,  coins=9),
]

# ─── Config.luau reader / writer ─────────────────────────────────────────────

def read_config() -> dict[str, Union[float, int]]:
    text = CONFIG_PATH.read_text(encoding="utf-8")
    out: dict[str, Union[float, int]] = {}
    for m in re.finditer(r'(\w+)\s*=\s*(-?[\d.]+)', text):
        key, raw = m.group(1), m.group(2)
        out[key] = float(raw) if '.' in raw else int(raw)
    return out


def write_config_key(key: str, value: Union[float, int]) -> tuple[str, str]:
    """Overwrite the first KEY = <number> in Config.luau. Returns (old, new) content."""
    old = CONFIG_PATH.read_text(encoding="utf-8")
    fmt = f"{value:.2f}" if isinstance(value, float) else str(int(value))
    new = re.sub(
        rf'({re.escape(key)}\s*=\s*)(-?[\d.]+)',
        lambda m: m.group(1) + fmt,
        old,
        count=1,
    )
    CONFIG_PATH.write_text(new, encoding="utf-8")
    return old, new


def config_snapshot(cfg: dict) -> dict[str, Any]:
    return {k: cfg.get(k) for k in (
        "SHRINK_RATE", "START_DELAY", "INITIAL_OFFSET",
        "ROOM_COUNT_MIN", "ROOM_COUNT_MAX", "BASE_DAMAGE",
    )}

# ─── Simulation (ported from PlaytestHarness.luau) ────────────────────────────

def _darkness_wall_x(cfg: dict, elapsed: float) -> float:
    offset      = float(cfg["INITIAL_OFFSET"])
    start_delay = float(cfg["START_DELAY"])
    shrink_rate = float(cfg["SHRINK_RATE"])
    if elapsed <= start_delay:
        return offset
    return offset + (elapsed - start_delay) * shrink_rate


def _simulate_run(archetype: dict, cfg: dict, room_count: int) -> tuple[float, bool, int]:
    """One Monte Carlo run. Returns (elapsed_sec, died, currency)."""
    tile  = float(cfg["TILE_SIZE"])
    stride = tile + CORRIDOR_LENGTH
    elapsed  = 0.0
    player_x = 0.0
    died     = False
    currency = 0

    for room_idx in range(1, room_count + 1):
        room_center = (room_idx - 1) * stride

        if room_idx > 1:
            elapsed  += CORRIDOR_LENGTH / archetype["speed"]
            player_x  = room_center - tile / 2
            if player_x < _darkness_wall_x(cfg, elapsed):
                died = True
                break

        traversal = tile * (1 + archetype["explore"] * 2) / archetype["speed"]
        traversal += archetype["combat"]
        if random.random() < archetype["idle_chance"]:
            traversal += archetype["idle_dur"]

        elapsed  += traversal
        player_x  = room_center + tile / 2
        currency += archetype["coins"] * (0.5 + archetype["explore"] * 0.5)

        if player_x < _darkness_wall_x(cfg, elapsed):
            died = True
            break

    return elapsed, died, int(currency)


def _simulate_archetype(archetype: dict, cfg: dict, room_count: int) -> dict:
    part_count = room_count * PARTS_PER_ROOM + (room_count - 1) * PARTS_PER_CORRIDOR
    fps = max(10.0, BASE_FPS - part_count * FPS_PART_PENALTY)

    total_time = 0.0
    deaths     = 0
    total_cur  = 0

    for _ in range(SIMS_PER_ARCHETYPE):
        t, died, coins = _simulate_run(archetype, cfg, room_count)
        total_time += t
        deaths     += int(died)
        total_cur  += coins

    return {
        "name":             archetype["name"],
        "avgTimeSec":       total_time / SIMS_PER_ARCHETYPE,
        "deathRate":        deaths / SIMS_PER_ARCHETYPE,
        "avgCurrency":      total_cur / SIMS_PER_ARCHETYPE,
        "estimatedFPS":     fps,
        "deaths":           deaths,
        "completions":      SIMS_PER_ARCHETYPE - deaths,
    }


def run_simulation(cfg: dict) -> dict:
    room_min = int(cfg["ROOM_COUNT_MIN"])
    room_max = int(cfg["ROOM_COUNT_MAX"])
    room_count = random.randint(room_min, room_max)

    archetype_results = [_simulate_archetype(a, cfg, room_count) for a in ARCHETYPES]

    total_deaths = sum(a["deaths"]           for a in archetype_results)
    total_sims   = SIMS_PER_ARCHETYPE * len(ARCHETYPES)
    total_time   = sum(a["avgTimeSec"]   * SIMS_PER_ARCHETYPE for a in archetype_results)
    total_cur    = sum(a["avgCurrency"]  * SIMS_PER_ARCHETYPE for a in archetype_results)
    avg_fps      = sum(a["estimatedFPS"] for a in archetype_results) / len(archetype_results)

    return {
        "archetypes":          archetype_results,
        "overallDeathRate":    total_deaths / total_sims,
        "overallAvgTimeSec":   total_time   / total_sims,
        "overallAvgCurrency":  total_cur    / total_sims,
        "estimatedFPS":        avg_fps,
        "roomCount":           room_count,
        "configSnapshot":      config_snapshot(cfg),
    }

# ─── Adjustment logic ─────────────────────────────────────────────────────────

def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def compute_adjustments(metrics: dict, cfg: dict) -> dict[str, Any]:
    """
    Priority:
      1. FPS hard floor → reduce rooms
      2. Death rate      → tune SHRINK_RATE
      3. Completion time → tune ROOM_COUNT
    Returns {key: new_value}; empty = already balanced.
    """
    adj: dict[str, Any] = {}

    dr  = metrics["overallDeathRate"]
    at  = metrics["overallAvgTimeSec"]
    fps = metrics["estimatedFPS"]

    shrink    = float(cfg.get("SHRINK_RATE", 1.0))
    rooms_min = int(cfg.get("ROOM_COUNT_MIN", 4))
    rooms_max = int(cfg.get("ROOM_COUNT_MAX", 8))

    # 1. FPS hard constraint
    if fps < TARGETS["fps_floor"]:
        new_min = int(_clamp(rooms_min - ROOM_COUNT_STEP, *ROOM_COUNT_BOUNDS))
        new_max = int(_clamp(rooms_max - ROOM_COUNT_STEP, new_min + 1, ROOM_COUNT_BOUNDS[1]))
        return {"ROOM_COUNT_MIN": new_min, "ROOM_COUNT_MAX": new_max}

    # 2. Death rate
    if dr > TARGETS["death_rate_max"]:
        adj["SHRINK_RATE"] = round(_clamp(shrink - SHRINK_RATE_STEP, *SHRINK_RATE_BOUNDS), 2)
    elif dr < TARGETS["death_rate_min"]:
        adj["SHRINK_RATE"] = round(_clamp(shrink + SHRINK_RATE_STEP, *SHRINK_RATE_BOUNDS), 2)

    # 3. Completion time
    if at > TARGETS["completion_time_max"]:
        new_min = int(_clamp(rooms_min - ROOM_COUNT_STEP, *ROOM_COUNT_BOUNDS))
        new_max = int(_clamp(rooms_max - ROOM_COUNT_STEP, new_min + 1, ROOM_COUNT_BOUNDS[1]))
        adj["ROOM_COUNT_MIN"] = new_min
        adj["ROOM_COUNT_MAX"] = new_max
    elif at < TARGETS["completion_time_min"]:
        new_min = int(_clamp(rooms_min + ROOM_COUNT_STEP, *ROOM_COUNT_BOUNDS))
        new_max = int(_clamp(rooms_max + ROOM_COUNT_STEP, new_min, ROOM_COUNT_BOUNDS[1]))
        adj["ROOM_COUNT_MIN"] = new_min
        adj["ROOM_COUNT_MAX"] = new_max

    return adj


def apply_adjustments(adj: dict[str, Any]) -> list[str]:
    diffs: list[str] = []
    for key, val in adj.items():
        old, new = write_config_key(key, val)
        if old != new:
            diff = list(difflib.unified_diff(
                old.splitlines(keepends=True),
                new.splitlines(keepends=True),
                fromfile="Config.luau (before)",
                tofile=f"Config.luau (after {key}={val})",
            ))
            if diff:
                diffs.append("".join(diff))
    return diffs


def is_balanced(metrics: dict) -> bool:
    dr  = metrics["overallDeathRate"]
    at  = metrics["overallAvgTimeSec"]
    fps = metrics["estimatedFPS"]
    return (
        TARGETS["death_rate_min"]        <= dr  <= TARGETS["death_rate_max"]
        and TARGETS["completion_time_min"] <= at  <= TARGETS["completion_time_max"]
        and fps >= TARGETS["fps_floor"]
    )

# ─── Report ───────────────────────────────────────────────────────────────────

def _fmt(seconds: float) -> str:
    m = int(seconds // 60)
    s = seconds % 60
    return f"{m}m {s:.0f}s" if m else f"{s:.1f}s"


def _check(v: float, lo: float, hi: float) -> str:
    return "OK" if lo <= v <= hi else "!!"


def generate_report(history: list[dict]) -> str:
    ts = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    lines = [
        "# Dungeon Sprint — Playtest Report",
        f"Generated: {ts}  |  Iterations run: {len(history)} / {MAX_ITERATIONS}",
        "",
        "## Balance Targets",
        "| Metric | Target |",
        "|--------|--------|",
        f"| Completion time | {_fmt(TARGETS['completion_time_min'])} – {_fmt(TARGETS['completion_time_max'])} |",
        f"| Death rate | {TARGETS['death_rate_min']*100:.0f}% – {TARGETS['death_rate_max']*100:.0f}% |",
        f"| FPS floor | >= {TARGETS['fps_floor']} |",
        f"| Currency | {TARGETS['currency_min']} – {TARGETS['currency_max']} |",
        "",
        "## Iteration Summary",
        "",
        "| # | Rooms | Shrink Rate | Start Delay | Avg Time | Death Rate | FPS | Currency | Status |",
        "|---|-------|-------------|-------------|----------|------------|-----|----------|--------|",
    ]

    for i, e in enumerate(history, 1):
        m   = e["metrics"]
        cfg = e["config_before"]
        at  = m["overallAvgTimeSec"]
        dr  = m["overallDeathRate"]
        fps = m["estimatedFPS"]
        cur = m["overallAvgCurrency"]
        rooms = f"{cfg.get('ROOM_COUNT_MIN')}–{cfg.get('ROOM_COUNT_MAX')}"
        status = "PASS" if is_balanced(m) else "FAIL"
        lines.append(
            f"| {i} | {rooms} | {cfg.get('SHRINK_RATE')} | {cfg.get('START_DELAY')}s "
            f"| {_fmt(at)} [{_check(at, TARGETS['completion_time_min'], TARGETS['completion_time_max'])}]"
            f"| {dr*100:.1f}% [{_check(dr, TARGETS['death_rate_min'], TARGETS['death_rate_max'])}]"
            f"| {fps:.0f} | {cur:.1f} | **{status}** |"
        )

    lines += ["", "## Per-Iteration Details", ""]

    for i, e in enumerate(history, 1):
        m    = e["metrics"]
        adj  = e["adjustments"]
        diffs = e["diffs"]

        lines += [
            f"### Iteration {i}",
            f"**Room count sampled:** {m['roomCount']}  ",
            f"**Config:** `SHRINK_RATE={e['config_before'].get('SHRINK_RATE')}  "
            f"START_DELAY={e['config_before'].get('START_DELAY')}  "
            f"ROOMS={e['config_before'].get('ROOM_COUNT_MIN')}-{e['config_before'].get('ROOM_COUNT_MAX')}`",
            "",
            "| Archetype | Avg Time | Death Rate | Currency | FPS |",
            "|-----------|----------|------------|----------|-----|",
        ]
        for a in m["archetypes"]:
            lines.append(
                f"| {a['name']} | {_fmt(a['avgTimeSec'])} "
                f"| {a['deathRate']*100:.1f}% | {a['avgCurrency']:.1f} | {a['estimatedFPS']:.0f} |"
            )

        if adj:
            lines += ["", f"**Adjustments:** `{adj}`"]
        else:
            lines += ["", "**Adjustments:** none — all metrics within target"]

        if diffs:
            lines += ["", "**Config.luau diff:**", ""]
            for d in diffs:
                lines += ["```diff", d.rstrip(), "```"]
        lines.append("")

    final = read_config()
    lines += [
        "## Final Config.luau State",
        "```lua",
        f"SHRINK_RATE    = {final.get('SHRINK_RATE')}",
        f"START_DELAY    = {final.get('START_DELAY')}",
        f"INITIAL_OFFSET = {final.get('INITIAL_OFFSET')}",
        f"ROOM_COUNT_MIN = {final.get('ROOM_COUNT_MIN')}",
        f"ROOM_COUNT_MAX = {final.get('ROOM_COUNT_MAX')}",
        "```",
    ]
    return "\n".join(lines)

# ─── Main ─────────────────────────────────────────────────────────────────────

def main() -> None:
    print("Dungeon Sprint — Autonomous Playtest Loop")
    print(f"Config: {CONFIG_PATH}")
    print(f"Targets: death {TARGETS['death_rate_min']*100:.0f}-{TARGETS['death_rate_max']*100:.0f}%  "
          f"time {_fmt(TARGETS['completion_time_min'])}-{_fmt(TARGETS['completion_time_max'])}  "
          f"fps >={TARGETS['fps_floor']}")
    print()

    history: list[dict] = []
    all_metrics: list[dict] = []

    for iteration in range(1, MAX_ITERATIONS + 1):
        cfg = read_config()
        snap = config_snapshot(cfg)

        print(f"-- Iter {iteration}/{MAX_ITERATIONS}  "
              f"shrink={snap['SHRINK_RATE']}  delay={snap['START_DELAY']}s  "
              f"rooms={snap['ROOM_COUNT_MIN']}-{snap['ROOM_COUNT_MAX']}")

        metrics = run_simulation(cfg)

        dr  = metrics["overallDeathRate"]
        at  = metrics["overallAvgTimeSec"]
        fps = metrics["estimatedFPS"]
        cur = metrics["overallAvgCurrency"]

        print(f"   rooms={metrics['roomCount']}  "
              f"death={dr*100:.1f}%  time={_fmt(at)}  fps={fps:.0f}  currency={cur:.1f}  "
              f"=> {'PASS' if is_balanced(metrics) else 'FAIL'}")

        adj   = compute_adjustments(metrics, cfg)
        diffs = apply_adjustments(adj) if adj else []

        if adj:
            print(f"   adjust: {adj}")
        else:
            print(f"   no adjustment needed")

        history.append({
            "iteration":     iteration,
            "config_before": snap,
            "metrics":       metrics,
            "adjustments":   adj,
            "diffs":         diffs,
        })
        all_metrics.append(metrics)

        if is_balanced(metrics) and not adj:
            print(f"\nConverged at iteration {iteration}.")
            break

    print()
    RESULTS_PATH.write_text(json.dumps(all_metrics, indent=2), encoding="utf-8")
    print(f"Results => {RESULTS_PATH}")

    report = generate_report(history)
    REPORT_PATH.write_text(report, encoding="utf-8")
    print(f"Report  => {REPORT_PATH}")


if __name__ == "__main__":
    main()
