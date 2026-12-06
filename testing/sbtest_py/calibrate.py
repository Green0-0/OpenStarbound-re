"""`sbtest calibrate`: measure screenshot noise and set per-shot visual policy.

Runs the selected client scenarios N times with the same seed. Run 1's shots become the
candidate baselines. Every other run is diffed against run 1 with zero allowance, and grid
cells that changed in any run are "noisy" (AI idle animations, particles, the random star
background on ships...). The result per shot, stored in visual.json under "<id>:<shot>":

- ignoreRegions: the noisy cells merged into rectangles. Changes there are not compared.
- compare=false ("review-only") when the noisy area is too large for masking to make sense.
  Such shots are still captured and listed in reports for an agent to look at.

Strict thresholds stay in force everywhere else, so a real regression outside the noisy
cells still fails. Without --yes this is a dry run that only prints the measured noise.
"""
import os
import shutil

import numpy as np

from . import imagediff, scenario_tiers, util

CELL = 32                 # px grid used for masking
REVIEW_ONLY_PERCENT = 35  # noisy area above this -> compare=false
CELL_MIN_PIXELS = 3       # changed pixels needed in a cell for it to count as noisy
DILATE = 1                # grow noisy areas by this many cells: noise moves a little between runs


def _shots(case):
    shots = {}
    for a in case.artifacts or []:
        if (a.get("type") or "") != "screenshot":
            continue
        name = a.get("name") or os.path.splitext(os.path.basename(a.get("path", "")))[0]
        p = a.get("path")
        if p and not os.path.isabs(p):
            p = os.path.join(case.outDir or "", p)
        if p and os.path.exists(p):
            shots[name] = p
    return shots


def noisy_cells(ref, others, tolerance):
    """-> (bool grid[h_cells, w_cells], image shape) of cells that changed between ref and any other."""
    a = imagediff._load(ref)
    h, w = a.shape[:2]
    gh, gw = (h + CELL - 1) // CELL, (w + CELL - 1) // CELL
    grid = np.zeros((gh, gw), dtype=bool)
    for o in others:
        b = imagediff._load(o)
        if b.shape != a.shape:
            grid[:] = True
            continue
        changed = np.abs(a - b).max(axis=2) > tolerance
        padded = np.zeros((gh * CELL, gw * CELL), dtype=np.int32)
        padded[:h, :w] = changed
        counts = padded.reshape(gh, CELL, gw, CELL).sum(axis=(1, 3))
        grid |= counts >= CELL_MIN_PIXELS
    return dilate(grid, DILATE), (h, w)


def dilate(grid, n):
    g = grid.copy()
    for _ in range(n):
        p = np.pad(g, 1)
        g = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
    return g


def cells_to_regions(grid):
    """Merge noisy cells into [x, y, w, h] rectangles: horizontal runs, then stack equal runs."""
    runs = []
    for cy in range(grid.shape[0]):
        cx = 0
        while cx < grid.shape[1]:
            if grid[cy, cx]:
                start = cx
                while cx < grid.shape[1] and grid[cy, cx]:
                    cx += 1
                runs.append([start, cy, cx - start, 1])
            else:
                cx += 1
    merged = []
    for r in runs:
        for m in merged:
            if m[0] == r[0] and m[2] == r[2] and m[1] + m[3] == r[1]:
                m[3] += 1
                break
        else:
            merged.append(list(r))
    return [[m[0] * CELL, m[1] * CELL, m[2] * CELL, m[3] * CELL] for m in merged]


def run(ctx, args, out):
    runs = max(2, int(args.runs))
    scs = scenario_tiers.selection(ctx, "client", include_special=("tool",) if args.filter else ())
    scs = [s for s in scs if "perf" not in s.tags and "multiplayer" not in s.tags]
    if not scs:
        out("calibrate: no client scenarios matched")
        return 2
    out("calibrate: %d scenarios x %d runs" % (len(scs), runs))
    per_run = []
    for i in range(runs):
        tier = scenario_tiers.run_client_tier(ctx, name="calib%d" % (i + 1), scs=scs, visual=False)
        out("  run %d: %s %s" % (i + 1, tier.status, tier.counts()))
        per_run.append({c.id: c for c in tier.cases})

    config = imagediff.load_config(ctx)
    tol = int(imagediff.thresholds(config, "", "").get("channelTolerance", 24))
    sc_cfg = config.setdefault("scenarios", {})
    plan = []
    for sc in scs:
        cases = [r.get(sc.id) for r in per_run]
        if any(c is None or c.status != "pass" for c in cases):
            sts = [c.status if c else "missing" for c in cases]
            out("  %-40s skipped: not every run passed %s" % (sc.id, sts))
            continue
        ref_shots = _shots(cases[0])
        for shot, ref in sorted(ref_shots.items()):
            others = [_shots(c).get(shot) for c in cases[1:]]
            others = [o for o in others if o]
            if len(others) < runs - 1:
                out("  %-40s %s: missing in some runs, skipped" % (sc.id, shot))
                continue
            grid, (h, w) = noisy_cells(ref, others, tol)
            pct = 100.0 * grid.mean()
            entry = {"calibratedRuns": runs, "noisyPercent": round(float(pct), 2)}
            if pct > REVIEW_ONLY_PERCENT:
                entry["compare"] = False
                entry["ignoreRegions"] = []
                verdict = "review-only"
            else:
                entry["ignoreRegions"] = cells_to_regions(grid)
                verdict = "masked %d regions" % len(entry["ignoreRegions"]) if entry["ignoreRegions"] else "exact"
            plan.append((sc.id, shot, ref, entry))
            out("  %-40s %-18s noise %6.2f%% -> %s" % (sc.id, shot, pct, verdict))

    if not args.yes:
        out("dry run: re-run with --yes to write baselines + visual.json. Check the run-1 images first:")
        out("  " + os.path.join(ctx.run_dir, "calib1"))
        return 0
    for sid, shot, ref, entry in plan:
        dst = scenario_tiers.baseline_shot(ctx, sid, shot)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(ref, dst)
        key = "%s:%s" % (sid, shot)
        keep = {k: v for k, v in sc_cfg.get(key, {}).items()
                if k not in ("ignoreRegions", "compare", "calibratedRuns", "noisyPercent")}
        keep.update(entry)
        sc_cfg[key] = keep
    util.write_json(os.path.join(ctx.testing, "visual.json"), config)
    out("calibrate: wrote %d baselines and visual.json policies" % len(plan))

    # Verify: one fresh run must pass against the new baselines + masks.
    out("calibrate: verification run")
    tier = scenario_tiers.run_client_tier(ctx, name="calib-verify", scs=scs, visual=True)
    bad = []
    for c in tier.cases:
        for v in c.extra.get("visual", []) if hasattr(c, "extra") else []:
            if v.get("status") == "fail":
                bad.append((c.id, v.get("shot"), v.get("reason")))
    if bad:
        for sid, shot, reason in bad:
            out("  STILL NOISY %s:%s: %s" % (sid, shot, reason))
        out("calibrate: re-run with more --runs, or set compare=false for these shots in visual.json")
        return 1
    out("calibrate: verification passed (%s)" % tier.counts())
    return 0
