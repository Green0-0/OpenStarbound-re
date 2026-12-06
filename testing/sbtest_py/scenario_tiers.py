"""Tiers 3-6: sim, client (+visual diff), perf, mp, soak."""
import os
import threading

from . import imagediff, perf, runner, scenarios, util
from .results import CaseResult, TierResult

_print_lock = threading.Lock()


def _progress(total):
    state = {"n": 0}
    from .report import case_line

    def on_done(case):
        with _print_lock:
            state["n"] += 1
            util.out("[%d/%d]%s" % (state["n"], total, case_line(case)))
    return on_done


def selection(ctx, tier, tags=None, include_special=(), exclude_slow=False):
    a = ctx.args
    filters = list(getattr(a, "filter", None) or [])
    tags = list(tags if tags is not None else _split(getattr(a, "tags", None)))
    all_sc = scenarios.discover(ctx)
    return scenarios.select(all_sc, ctx, tier=tier, tags=tags, filters=filters,
                            include_special=include_special, exclude_slow=exclude_slow)


def _split(v):
    if not v:
        return []
    if isinstance(v, list):
        out = []
        for x in v:
            out += [s for s in x.split(",") if s.strip()]
        return out
    return [s for s in v.split(",") if s.strip()]


def _empty_note(tier, ctx, what):
    tier.notes.append("no %s scenarios matched (filter=%s tags=%s profile=%s)" % (
        what, getattr(ctx.args, "filter", None), getattr(ctx.args, "tags", None), ctx.profile_name))


# --- sim ---------------------------------------------------------------------------------------

def run_sim_tier(ctx, name="sim", tags=None, exclude_slow=False, scs=None):
    tier = TierResult(name, "Tier 3: sim scenarios" if name == "sim" else name)
    scs = scs if scs is not None else selection(ctx, "sim", tags=tags, exclude_slow=exclude_slow)
    if not scs:
        _empty_note(tier, ctx, "sim")
        return tier.finish()
    if not ctx.binary("sbtest_tool"):
        tier.add(CaseResult(name, "sbtest_tool", "missing",
                            error="dist/sbtest_tool not built (%s); %d sim scenarios not run" % (ctx.dist, len(scs))))
        return tier.finish()
    jobs = ctx.default_jobs("sim")
    sched = runner.Scheduler(ctx, jobs, ctx.memory_per_process_mb("sim"), on_done=_progress(len(scs)))
    tier.notes.append("%d scenarios, -j %d (~%d MB/process, MemAvailable %d MB at start)" % (
        len(scs), jobs, ctx.memory_per_process_mb("sim"), util.mem_available_mb()))
    for c in sched.run(scs, lambda sc: runner.run_sim(ctx, sc, tier=name)):
        tier.add(c)
    tier.notes.append("max parallel processes: %d" % sched.max_parallel)
    return tier.finish()


# --- client + visual -----------------------------------------------------------------------------

def baseline_shot(ctx, sid, shot):
    return os.path.join(ctx.testing, "baselines", "screenshots", sid, "%s.png" % shot)


def apply_visual(ctx, case, config=None):
    """Compare every screenshot artifact of a client case to its baseline."""
    config = config if config is not None else imagediff.load_config(ctx)
    vis = []
    for a in case.artifacts or []:
        if (a.get("type") or "") != "screenshot":
            continue
        shot = a.get("name") or os.path.splitext(os.path.basename(a.get("path", "")))[0]
        cur = a.get("path")
        if cur and not os.path.isabs(cur):
            cur = os.path.join(case.outDir or "", cur)
        base = baseline_shot(ctx, case.id, shot)
        entry = {"shot": shot, "current": cur, "baseline": base}
        if not cur or not os.path.exists(cur):
            entry.update(status="fail", reason="screenshot file missing: %s" % cur)
        elif not os.path.exists(base):
            entry.update(status="new", reason="no baseline yet (sbtest baseline --screenshots to accept)")
        elif imagediff.thresholds(config, case.id, shot).get("compare") is False:
            # calibrated as too noisy to diff (sbtest calibrate): captured for review only
            entry.update(status="review", reason="review-only shot (visual.json compare=false)")
        else:
            thr = imagediff.thresholds(config, case.id, shot)
            prefix = os.path.join(case.outDir, "visual", util.safe_name(shot))
            os.makedirs(os.path.dirname(prefix), exist_ok=True)
            r = imagediff.compare(base, cur, thr, out_prefix=prefix)
            entry.update(status="pass" if r["ok"] else "fail", reason=r["reason"],
                         changedPercent=r.get("changedPercent"), blurChangedPercent=r.get("blurChangedPercent"),
                         images=r.get("images", {}), changedBox=r.get("changedBox"))
        vis.append(entry)
        if entry["status"] == "fail":
            case.checks.append({"name": "visual:%s" % shot, "ok": False, "msg": entry["reason"]})
            if case.status == "pass":
                case.status = "fail"
        elif entry["status"] == "new":
            case.notes.append("visual %s: new screenshot, no baseline (%s)" % (shot, cur))
    if vis:
        case.extra["visual"] = vis
    return case


def run_client_tier(ctx, name="client", tags=None, exclude_slow=False, scs=None, visual=True):
    tier = TierResult(name, "Tier 4: client scenarios (GPU, offscreen)")
    scs = scs if scs is not None else selection(ctx, "client", tags=tags, exclude_slow=exclude_slow)
    if not scs:
        _empty_note(tier, ctx, "client")
        return tier.finish()
    if not ctx.binary("starbound"):
        tier.add(CaseResult(name, "starbound", "missing", error="dist/starbound not built"))
        return tier.finish()
    jobs = ctx.default_jobs("client")
    config = imagediff.load_config(ctx)
    sched = runner.Scheduler(ctx, jobs, ctx.memory_per_process_mb("client"), on_done=_progress(len(scs)))

    def go(sc):
        c = runner.run_client(ctx, sc, tier=name)
        if visual and c.status not in ("missing",):
            apply_visual(ctx, c, config)
        return c
    for c in sched.run(scs, go):
        tier.add(c)
    tier.notes.append("%d client scenarios, -j %d" % (len(scs), jobs))
    return tier.finish()


# --- perf ----------------------------------------------------------------------------------------

def run_perf_tier(ctx, repeat=3, scs=None, tags=None):
    tier = TierResult("perf", "Tier 5: perf (median of %d runs vs baselines/perf/%s.json)" % (repeat, ctx.profile_name))
    if scs is None:
        tags = list(tags if tags is not None else _split(getattr(ctx.args, "tags", None)))
        all_sc = scenarios.discover(ctx)
        filters = list(getattr(ctx.args, "filter", None) or [])
        scs = scenarios.select(all_sc, ctx, tags=(tags or []) + ["+perf"], filters=filters, include_special=("perf",))
    if not scs:
        _empty_note(tier, ctx, "perf-tagged")
        return tier.finish()
    baseline = perf.load_baseline(ctx)
    # perf runs serially: parallel processes would disturb each other's timings
    progress = _progress(len(scs))
    for sc in scs:
        runs, last = [], None
        for i in range(repeat):
            c = runner.run_sim(ctx, sc, tier="perf") if sc.tier == "sim" else runner.run_client(ctx, sc, tier="perf")
            last = c
            if c.status != "pass":
                break
            runs.append(c.metrics)
        case = last
        case.rerun = (case.rerun or "").replace(" sim ", " perf ").replace(" client ", " perf ")
        if case.status == "pass":
            agg = perf.aggregate(runs)
            cmp = perf.compare(sc.id, agg, baseline)
            case.metrics = {k: v["median"] for k, v in agg.items()}
            case.extra["perf"] = cmp
            case.extra["perfAggregate"] = agg
            for r in cmp:
                if r["status"] == "regressed":
                    case.checks.append({"name": "perf:%s" % r["metric"], "ok": False,
                                        "msg": "%.4g vs baseline %.4g (%+.1f%% > %s%%, %s is better)%s" % (
                                            r["current"], r["baseline"], r["deltaPct"], r["tolerancePct"],
                                            r["better"], " [noisy: spread %.0f%%]" % r["spreadPct"] if r.get("noisy") else "")})
                    case.status = "fail"
                elif r["status"] == "improved":
                    case.notes.append("perf %s improved %+.1f%% (consider `sbtest baseline --perf`)" % (r["metric"], r["deltaPct"]))
            if cmp and all(r["status"] == "new" for r in cmp) and case.status == "pass":
                case.status = "new"
                case.notes.append("no perf baseline for %s (sbtest baseline --perf to record)" % sc.id)
        progress(case)
        tier.add(case)
        if ctx.fail_fast and case.failed:
            break
    return tier.finish()


# --- mp / soak -----------------------------------------------------------------------------------

def run_mp_tier(ctx, scs=None):
    tier = TierResult("mp", "Tier 6: multiplayer (dedicated server + clients)")
    if scs is None:
        scs = selection(ctx, "client", tags=_split(getattr(ctx.args, "tags", None)) + ["+multiplayer"],
                        include_special=("multiplayer",))
    if not scs:
        _empty_note(tier, ctx, "multiplayer-tagged client")
        return tier.finish()
    progress = _progress(len(scs))
    for sc in scs:
        c = runner.run_mp(ctx, sc)
        progress(c)
        tier.add(c)
        if ctx.fail_fast and c.failed:
            break
    return tier.finish()


def run_soak_tier(ctx, leak_mb=400.0):
    """soak-tagged scenarios with long timeouts; RSS sampled every 5 s, growth beyond leak_mb fails."""
    tier = TierResult("soak", "Tier 6: soak")
    all_sc = scenarios.discover(ctx)
    scs = scenarios.select(all_sc, ctx, tags=_split(getattr(ctx.args, "tags", None)) + ["+soak"],
                           filters=list(getattr(ctx.args, "filter", None) or []), include_special=("soak",))
    if not scs:
        _empty_note(tier, ctx, "soak-tagged")
        return tier.finish()
    progress = _progress(len(scs))
    for sc in scs:
        if sc.tier == "sim":
            c = runner.run_sim(ctx, sc, tier="soak", series_every=5)
        else:
            c = runner.run_client(ctx, sc, tier="soak", series_every=5)
        series = c.extra.get("rssSeries") or []
        if len(series) >= 4:
            # compare the second quarter (after warm-up) with the last quarter
            q = max(1, len(series) // 4)
            early = sorted(v for _, v in series[q:2 * q])[len(series[q:2 * q]) // 2]
            late = sorted(v for _, v in series[-q:])[len(series[-q:]) // 2]
            growth = late - early
            c.metrics["rssEarlyMB"], c.metrics["rssLateMB"], c.metrics["rssGrowthMB"] = early, late, round(growth, 1)
            ok = growth <= leak_mb
            c.checks.append({"name": "rss_growth", "ok": ok,
                             "msg": "RSS grew %.0f MB from warm-up to end (limit %.0f MB)" % (growth, leak_mb)})
            if not ok and c.status == "pass":
                c.status = "fail"
        progress(c)
        tier.add(c)
    return tier.finish()
