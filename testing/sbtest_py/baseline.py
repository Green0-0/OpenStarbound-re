"""`sbtest baseline`: accept results of a run as new baselines. Explicit opt-in only:
without --yes it only prints what would change."""
import os
import shutil

from . import assetsdiff, perf, util
from .report import load

NON_VISUAL_BAD = {"crash", "error", "timeout", "missing", "skip"}


def run(ctx, args, out):
    rep, run_dir = load(ctx, args.run or "latest")
    if rep.get("profile") and rep["profile"] != ctx.profile_name and not getattr(args, "profile", None):
        ctx.profile_name = rep["profile"]
    kinds = [k for k in ("screenshots", "perf", "assets") if getattr(args, k, False)]
    if not kinds:
        out("baseline: choose what to accept: --screenshots, --perf and/or --assets (from run %s)" % rep["runId"])
        return 2
    filters = list(args.filter or [])
    changes = []
    for t in rep["tiers"]:
        for c in t["cases"]:
            if filters and not any(util.id_matches(c["id"], f) for f in filters):
                continue
            if "screenshots" in kinds and c.get("visual"):
                other_bad = [x for x in c.get("checks") or [] if not x.get("ok", True)
                             and not str(x.get("name", "")).startswith("visual:")]
                if c["status"] in NON_VISUAL_BAD or other_bad:
                    out("  skip %s: scenario itself did not pass (%s)" % (c["id"], c["status"]))
                    continue
                for v in c["visual"]:
                    if v.get("current") and os.path.exists(v["current"]) and v.get("status") in ("new", "fail", "pass"):
                        if v["status"] == "pass" and not args.all:
                            continue
                        changes.append(("screenshot", v["current"], v["baseline"], v["status"]))
    if "perf" in kinds:
        per_sc = {}
        for t in rep["tiers"]:
            for c in t["cases"]:
                if filters and not any(util.id_matches(c["id"], f) for f in filters):
                    continue
                agg = c.get("perfAggregate")
                if agg and c["status"] in ("pass", "fail", "new"):
                    per_sc[c["id"]] = agg
        if per_sc:
            path = perf.baseline_path(ctx, rep.get("profile"))
            new = perf.make_baseline(util.read_json(path, {}), rep.get("profile"), per_sc)
            changes.append(("perf", None, path, "%d scenarios" % len(per_sc), new))
    if "assets" in kinds:
        for t in rep["tiers"]:
            for c in t["cases"]:
                if c["id"] == "validate-assets" and "failureItems" in c:
                    path = os.path.join(ctx.testing, "baselines", "assets_known.json")
                    new = assetsdiff.make_known(c["failureItems"], rep.get("profile"), util.read_json(path))
                    changes.append(("assets", None, path, "%d known failures" % len(c["failureItems"]), new))
    if not changes:
        out("baseline: nothing to accept from run %s" % rep["runId"])
        return 0
    for ch in changes:
        if ch[0] == "screenshot":
            out("  %s screenshot %s -> %s" % ("UPDATE" if ch[3] == "fail" else ("NEW" if ch[3] == "new" else "REWRITE"),
                                             ch[1], os.path.relpath(ch[2], ctx.repo)))
        else:
            out("  %s baseline %s (%s)" % (ch[0], os.path.relpath(ch[2], ctx.repo), ch[3]))
    if not args.yes:
        out("dry run: re-run with --yes to write these baselines. Review the images/metrics first.")
        return 0
    for ch in changes:
        if ch[0] == "screenshot":
            os.makedirs(os.path.dirname(ch[2]), exist_ok=True)
            shutil.copyfile(ch[1], ch[2])
        else:
            util.write_json(ch[2], ch[4])
    out("baseline: wrote %d updates" % len(changes))
    return 0
