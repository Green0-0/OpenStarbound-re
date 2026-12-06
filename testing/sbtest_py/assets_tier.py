"""Tier 2: `sbtest_tool validate-assets`, diffed against testing/baselines/assets_known.json
so only NEW failures fail the tier."""
import os

from . import assetsdiff, procrun, util
from .results import CaseResult, TierResult

KNOWN = os.path.join("baselines", "assets_known.json")


def run(ctx, fast=False, kinds=None):
    tier = TierResult("assets", "Tier 2: asset validation" + (" (fast)" if fast else ""))
    tool = ctx.binary("sbtest_tool")
    if not tool:
        tier.add(CaseResult("assets", "validate-assets", "missing",
                            error="dist/sbtest_tool not built (%s); assets tier not run" % ctx.dist))
        return tier.finish()
    out_dir = ctx.case_dir("assets", "validate-assets")
    boot = ctx.bootconfig(out_dir)
    jpath = os.path.join(out_dir, "validate-assets.json")
    cmd = [tool, "validate-assets", "-bootconfig", boot, "--json", jpath]
    if kinds:
        cmd += ["--kinds", kinds]
    if fast:
        cmd += ["--fast"]
    util.write_json(os.path.join(out_dir, "cmd.json"), {"cmd": cmd})
    proc = procrun.run(cmd, cwd=ctx.dist, timeout=(400 if not fast else 200) * ctx.timeout_scale,
                       output_path=os.path.join(out_dir, "stdout.txt"), env={"SBTEST": "1"})
    ctx.record_memory("sim", proc.peak_rss_mb)
    data = util.read_json(jpath)
    rerun = " ".join([ctx.sbtest_cmd(), "assets"] + (["--fast"] if fast else []) + ctx.dist_flag())
    case = CaseResult("assets", "validate-assets", "pass", outDir=out_dir, wallSeconds=round(proc.wall, 2),
                      rerun=rerun)
    case.extra["peakRssMB"] = round(proc.peak_rss_mb, 1)
    case.extra["engineLog"] = procrun.scan_engine_logs(procrun.log_files(out_dir))
    if data is None:
        case.status = "crash" if proc.crashed else ("timeout" if proc.timed_out else "error")
        case.error = "validate-assets wrote no JSON report (%s)" % proc.describe()
        case.extra["logTail"] = util.tail_file(os.path.join(out_dir, "stdout.txt"), 40)
        case.extra["stackTrace"] = procrun.extract_stack(util.tail_file(os.path.join(out_dir, "stdout.txt"), 300))
        tier.add(case)
        return tier.finish()
    if isinstance(data, dict):
        for k in ("counts", "checked", "summary", "stats"):
            if k in data and isinstance(data[k], (dict, int)):
                case.metrics[k] = data[k]
    failures = assetsdiff.read_report(data)
    known = assetsdiff.read_known(util.read_json(os.path.join(ctx.testing, KNOWN)), ctx.profile_name)
    new, old, fixed = assetsdiff.diff(failures, known)
    case.metrics.update({"failures": len(failures), "new": len(new), "known": len(old)})
    for f in new:
        case.checks.append({"name": "asset:%s" % assetsdiff.key(f), "ok": False, "msg": f.get("msg", "")})
    if new:
        case.status = "fail"
        case.error = "%d new asset failures (not in testing/%s)" % (len(new), KNOWN)
    elif proc.crashed:
        case.status = "crash"
        case.error = "validate-assets %s" % proc.describe()
    if old:
        case.notes.append("%d known failures ignored (baseline testing/%s)" % (len(old), KNOWN))
    if fixed:
        case.notes.append("%d baseline entries no longer fail (refresh with `sbtest baseline --assets`): %s"
                          % (len(fixed), ", ".join(fixed[:10])))
    case.extra["failureItems"] = failures
    tier.add(case)
    return tier.finish()
