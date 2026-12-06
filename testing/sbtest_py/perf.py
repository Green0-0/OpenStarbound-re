"""Perf metric comparison against testing/baselines/perf/<profile>.json.

Baseline format:
{ "profile": "vanilla", "updated": "...", "defaults": {"tolerance": 10},
  "scenarios": { "<scenario id>": { "<metric>": {"value": 12.5, "tolerance": 10,
                                                "better": "lower|higher|either", "minDelta": 0.0} } } }
Scenarios run --repeat times (default 3); the median is compared. Regressions beyond
tolerance % (and beyond minDelta absolute) fail; improvements are reported as notes.
"""
import os
import statistics

from . import util

LOWER_HINTS = ("_ms", "time", "seconds", "_secs", "_mb", "bytes", "memory", "rss", "latency", "_lag", "_ticks")
HIGHER_HINTS = ("fps", "rate", "throughput", "persec", "per_sec", "ups", "score", "speedup")


def guess_direction(name):
    n = name.lower()
    if any(h in n for h in HIGHER_HINTS):
        return "higher"
    if n in ("ms", "mb", "lag") or any(n.endswith(h) for h in LOWER_HINTS):
        return "lower"
    # timings anywhere in the name: tick_ms_avg, frame_ms_p95, render_cpu_ms_mean, wall_per_600_ticks
    if "_ms" in n or n.startswith("ms_") or "seconds" in n or n.startswith("wall") or "_mb" in n:
        return "lower"
    return "either"


def default_settings(name, sid=""):
    """Tolerance/minDelta defaults by metric shape. Max values are single spikes (GC, chunk
    generation, scheduler) and only catch order-of-magnitude regressions; counts are exact
    sanity values, not performance."""
    n = name.lower()
    if "count" in n or n in ("alive", "entities"):
        return {"tolerance": 0.01}
    if n.endswith("_max") or "_max_" in n:
        return {"tolerance": 150}
    client = sid.startswith("client/")  # realtime, shares the desktop: noisier than the sim
    if "_ms" in n or "seconds" in n or n.startswith("wall"):
        if client:
            return {"tolerance": 40, "minDelta": 1.5 if "_ms" in n else 0.1}
        return {"tolerance": 20, "minDelta": 0.5 if "_ms" in n else 0.05}
    if any(h in n for h in HIGHER_HINTS):
        return {"tolerance": 20}
    return {"tolerance": 0.01}


def baseline_path(ctx, profile=None):
    return os.path.join(ctx.testing, "baselines", "perf", "%s.json" % (profile or ctx.profile_name))


def load_baseline(ctx):
    return util.read_json(baseline_path(ctx), {}) or {}


def aggregate(runs):
    """runs: list of metric dicts -> {metric: {median, min, max, n, spreadPct}}"""
    vals = {}
    for m in runs:
        for k, v in (m or {}).items():
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                vals.setdefault(k, []).append(float(v))
    out = {}
    for k, vs in vals.items():
        med = statistics.median(vs)
        spread = (max(vs) - min(vs)) / abs(med) * 100.0 if med else 0.0
        out[k] = {"median": med, "min": min(vs), "max": max(vs), "n": len(vs), "spreadPct": round(spread, 2)}
    return out


def compare(sid, agg, baseline):
    """-> list of comparison dicts {metric, status: pass|regressed|improved|new, ...}"""
    base_sc = (baseline.get("scenarios") or {}).get(sid) or {}
    default_tol = float((baseline.get("defaults") or {}).get("tolerance", 10))
    out = []
    for metric, a in sorted(agg.items()):
        cur = a["median"]
        b = base_sc.get(metric)
        if b is None:
            out.append({"metric": metric, "status": "new", "current": cur, "spreadPct": a["spreadPct"]})
            continue
        if not isinstance(b, dict):
            b = {"value": b}
        base = float(b.get("value"))
        tol = float(b.get("tolerance", default_tol))
        better = b.get("better") or guess_direction(metric)
        min_delta = float(b.get("minDelta", 0.0))
        delta = cur - base
        pct = (delta / abs(base) * 100.0) if base else (0.0 if delta == 0 else float("inf"))
        worse = (better == "lower" and delta > 0) or (better == "higher" and delta < 0) or better == "either"
        beyond = abs(pct) > tol and abs(delta) > min_delta
        if beyond and worse:
            st = "regressed"
        elif beyond:
            st = "improved"
        else:
            st = "pass"
        r = {"metric": metric, "status": st, "current": cur, "baseline": base, "deltaPct": round(pct, 2),
             "tolerancePct": tol, "better": better, "spreadPct": a["spreadPct"], "n": a["n"]}
        if a["spreadPct"] > tol:
            r["noisy"] = True
        out.append(r)
    return out


def make_baseline(existing, profile, per_scenario_agg, keep_settings=True):
    data = dict(existing or {})
    data["profile"] = profile
    data["updated"] = util.now_id()
    data.setdefault("defaults", {"tolerance": 10})
    scs = data.setdefault("scenarios", {})
    for sid, agg in per_scenario_agg.items():
        old = scs.get(sid, {})
        new = {}
        for metric, a in agg.items():
            prev = old.get(metric) if isinstance(old.get(metric), dict) else {}
            entry = {"value": round(a["median"], 6)}
            if keep_settings:
                for k in ("tolerance", "better", "minDelta"):
                    if k in prev:
                        entry[k] = prev[k]
            entry.setdefault("better", guess_direction(metric))
            for k, v in default_settings(metric, sid).items():
                entry.setdefault(k, v)
            new[metric] = entry
        scs[sid] = new
    return data
