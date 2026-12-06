"""sbtest command line. Run `testing/sbtest -h` or `testing/sbtest <command> -h`."""
import argparse
import json
import os
import signal
import subprocess
import sys
import time

from . import (assets_tier, baseline, build, calibrate, context, doctor, impact, procrun, report, runner, scenario_tiers,
               scenarios, static_tier, unit_tier, util)
from .results import CaseResult, TierResult

DESCRIPTION = """sbtest: test runner for OpenStarbound-re (see testing/README.md).

Which command for which change (details in README):
  any change, fast feedback      sbtest quick          (~1-3 min)
  after editing anything         sbtest changed        (git diff -> tiers/tags, prints why)
  combat/projectile/monster/...  sbtest sim --tags combat,projectile
  UI / rendering                 sbtest client [--filter client/ui]   then look at the PNGs
  look at the game               sbtest shot --world arena --pos 100,105
  before handing off a big change  sbtest full
Exit code: 0 PASS, 1 FAIL, 2 INCOMPLETE (a tier could not run) or NOTHING RAN (filters matched nothing), 130 interrupted."""


def common_parser():
    p = argparse.ArgumentParser(add_help=False)
    g = p.add_argument_group("common options")
    g.add_argument("--profile", help="asset profile from testing/profiles.json (default vanilla; env SBTEST_PROFILE)")
    g.add_argument("--dist", help="dist/ directory with the binaries to test (env SBTEST_DIST); "
                                  "the tree under test defaults to its parent (use for worktrees)")
    g.add_argument("--repo", help="tree under test (assets/, testing/assets) if not the parent of --dist")
    g.add_argument("-j", "--jobs", type=int, help="parallel engine processes (default: about cores/2, RAM-limited)")
    g.add_argument("--filter", action="append", help="scenario id glob or prefix, e.g. sim/combat or '*melee*' (repeatable)")
    g.add_argument("--tags", action="append", help="comma list: x = any of, +x = required, !x = excluded")
    g.add_argument("--seed", help="run seed (default 1234; 'random' picks one and records it)")
    g.add_argument("--param", action="append", metavar="K=V", help="scenario parameter, JSON-parsed if valid (repeatable)")
    g.add_argument("--keep", action="store_true", help="keep per-case storage dirs of passing cases")
    g.add_argument("--json", action="store_true", help="print report.json to stdout (human output goes to stderr)")
    g.add_argument("--timeout-scale", type=float, help="multiply all timeouts (slow machine, debugging)")
    g.add_argument("--fail-fast", action="store_true", help="stop after the first failure")
    return p


def build_parser():
    common = common_parser()
    ap = argparse.ArgumentParser(prog="sbtest", description=DESCRIPTION,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="command", metavar="command")

    def add(name, help_):
        return sub.add_parser(name, help=help_, parents=[common], description=help_)

    p = add("list", "list scenarios (from --! headers)")
    p.add_argument("--tier", choices=["sim", "client"])
    p.add_argument("--all", action="store_true", help="include perf/soak/multiplayer/tool scenarios")
    p = add("static", "tier 0: JSON/patch lint, Lua syntax, scenario headers (<20 s)")
    p.add_argument("--path", action="append", default=[], help="extra loose asset source dir to lint")
    p.add_argument("--only", help="comma list of json,lua,meta")
    p = add("unit", "tier 1: core_tests + game_tests (gtest)")
    p.add_argument("--only", help="core_tests or game_tests")
    p.add_argument("--gtest-filter", help="positive gtest filter, e.g. 'ItemTest.*'")
    p.add_argument("--no-known", action="store_true", help="ignore baselines/unit_known.json (run skipped tests too)")
    p.add_argument("--test-timeout", type=float, default=120.0, help="per-test timeout in seconds (default 120)")
    p = add("assets", "tier 2: sbtest_tool validate-assets vs baselines/assets_known.json")
    p.add_argument("--fast", action="store_true")
    p.add_argument("--kinds", help="comma list passed to validate-assets --kinds")
    add("sim", "tier 3: headless sim scenarios (parallel)")
    p = add("client", "tier 4: client scenarios (GPU offscreen) + screenshot diff")
    p.add_argument("--no-visual", action="store_true", help="skip screenshot comparison")
    p.add_argument("--window", action="store_true", help="show a real window instead of offscreen")
    p = add("perf", "tier 5: perf-tagged scenarios, median of --repeat runs vs baselines/perf/<profile>.json")
    p.add_argument("--repeat", type=int, default=3)
    p = add("mp", "tier 6: multiplayer-tagged client scenarios against a dedicated server")
    p.add_argument("--window", action="store_true")
    p = add("soak", "tier 6: soak-tagged scenarios, long timeouts, RSS growth check")
    p.add_argument("--leak-mb", type=float, default=400.0)
    p.add_argument("--window", action="store_true")
    add("quick", "static + core_tests + assets --fast + sim smoke (not slow)")
    p = add("full", "static + unit + assets + sim + client + perf")
    p.add_argument("--with-mp", action="store_true", help="also run the mp tier")
    p.add_argument("--repeat", type=int, default=3)
    p = add("changed", "pick tiers/tags from git diff + testing/impact.json and run them")
    p.add_argument("--base", help="git base ref (default: merge-base of HEAD with main)")
    p.add_argument("--dry-run", "--plan", action="store_true", help="only print the plan")
    p.add_argument("--files", nargs="+", help="use these repo-relative paths instead of git diff")
    p.add_argument("--repeat", type=int, default=3)
    p = add("shot", "take screenshots via /sbtest/scenarios/client/tools/shot.lua and print the PNG paths")
    p.add_argument("--world", default="arena", help="arena | planet:<type>[:seed] | instance:<name> | ship[:species] | "
                                                    "celestial:<coord> | dungeon:<name> | JSON world spec")
    p.add_argument("--pos", help="camera/player position x,y")
    p.add_argument("--zoom", type=float)
    p.add_argument("--spawn", action="append", default=[], help="monster:<type>@x,y | npc:<species>:<type>@x,y | "
                                                                  "item:<name>@x,y | object:<name>@x,y | JSON (repeatable)")
    p.add_argument("--delay", type=int, help="ticks to wait before the shot")
    p.add_argument("--hide-ui", action="store_true")
    p.add_argument("--size", default="1280x720", help="window size WxH")
    p.add_argument("--name", default="shot", help="screenshot name")
    p.add_argument("--count", type=int, help="number of shots")
    p.add_argument("--interval", type=int, help="ticks between shots")
    p.add_argument("--window", action="store_true")
    p = add("baseline", "accept screenshots / perf metrics / asset failures of a run as baselines")
    p.add_argument("--run", help="run id or dir (default latest)")
    p.add_argument("--screenshots", action="store_true")
    p.add_argument("--perf", action="store_true")
    p.add_argument("--assets", action="store_true")
    p.add_argument("--all", action="store_true", help="also rewrite screenshots that already match")
    p.add_argument("--yes", action="store_true", help="actually write (default is a dry run)")
    p = add("calibrate", "run client scenarios N times, mask screen regions that vary between identical runs, write baselines")
    p.add_argument("--runs", type=int, default=5, help="runs per scenario (default 5)")
    p.add_argument("--yes", action="store_true", help="actually write baselines + visual.json (default is a dry run)")
    p = add("report", "re-print a run's summary (default latest)")
    p.add_argument("run", nargs="?", default="latest")
    p.add_argument("--md", action="store_true", help="print summary.md")
    p = add("build", "incremental engine build of the tree under test (never above -j 6)")
    p.add_argument("--target", nargs="+", help="e.g. sbtest_tool starbound")
    p.add_argument("--configure", action="store_true")
    p.add_argument("--detach", action="store_true", help="run in background, write testing/out/build-<tree>.done")
    p.add_argument("--preset", default="linux-release")
    p = add("doctor", "check binaries, assets, profiles, GPU/offscreen, memory")
    p.add_argument("--offscreen", action="store_true", help="also launch the client offscreen for a smoke probe")
    add("selftest", "run the runner's own unit tests (mock tool/client)")
    return ap


# --- tier helpers -----------------------------------------------------------------------------------

def selftest_tier(ctx):
    tier = TierResult("selftest", "sbtest self-tests")
    out_dir = ctx.case_dir("selftest", "unittest")
    tests = os.path.join(context.HERE, "tests")
    t0 = time.time()
    r = subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", tests, "-t", context.TESTING_DIR],
                       capture_output=True, text=True, cwd=context.TESTING_DIR)
    with open(os.path.join(out_dir, "stdout.txt"), "w") as f:
        f.write(r.stdout + r.stderr)
    c = CaseResult("selftest", "sbtest_py/tests", "pass" if r.returncode == 0 else "fail",
                   wallSeconds=round(time.time() - t0, 2), outDir=out_dir,
                   rerun="python3 -m unittest discover -s %s -t %s" % (tests, context.TESTING_DIR))
    if r.returncode != 0:
        lines = (r.stdout + r.stderr).splitlines()
        c.error = "\n".join([l for l in lines if l.startswith(("FAIL:", "ERROR:"))][:20] or lines[-20:])
    last = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith("Ran ")]
    if last:
        c.notes.append(last[-1])
    tier.add(c)
    return tier.finish()


def _tags_arg(ctx):
    return scenario_tiers._split(getattr(ctx.args, "tags", None))


def tiers_for(ctx, cmd):
    a = ctx.args
    if cmd == "static":
        only = set(a.only.split(",")) if a.only else None
        return [lambda: static_tier.run(ctx, extra_dirs=a.path, only=only)]
    if cmd == "unit":
        bins = [a.only] if a.only else ["core_tests", "game_tests"]
        return [lambda: unit_tier.run(ctx, bins, a.gtest_filter, use_known=not a.no_known, per_test=a.test_timeout)]
    if cmd == "assets":
        return [lambda: assets_tier.run(ctx, fast=a.fast, kinds=a.kinds)]
    if cmd == "sim":
        return [lambda: scenario_tiers.run_sim_tier(ctx)]
    if cmd == "client":
        return [lambda: scenario_tiers.run_client_tier(ctx, visual=not a.no_visual)]
    if cmd == "perf":
        return [lambda: scenario_tiers.run_perf_tier(ctx, repeat=a.repeat)]
    if cmd == "mp":
        return [lambda: scenario_tiers.run_mp_tier(ctx)]
    if cmd == "soak":
        return [lambda: scenario_tiers.run_soak_tier(ctx, leak_mb=a.leak_mb)]
    if cmd == "selftest":
        return [lambda: selftest_tier(ctx)]
    if cmd == "quick":
        tags = _tags_arg(ctx) or ["smoke"]
        return [lambda: static_tier.run(ctx),
                lambda: unit_tier.run(ctx, ["core_tests"]),
                lambda: assets_tier.run(ctx, fast=True),
                lambda: scenario_tiers.run_sim_tier(ctx, tags=tags, exclude_slow=True)]
    if cmd == "full":
        fns = [lambda: static_tier.run(ctx), lambda: unit_tier.run(ctx), lambda: assets_tier.run(ctx),
               lambda: scenario_tiers.run_sim_tier(ctx), lambda: scenario_tiers.run_client_tier(ctx),
               lambda: scenario_tiers.run_perf_tier(ctx, repeat=a.repeat)]
        if a.with_mp:
            fns.append(lambda: scenario_tiers.run_mp_tier(ctx))
        return fns
    raise ValueError(cmd)


def changed_tiers(ctx, out):
    a = ctx.args
    data = impact.load_rules(ctx)
    if a.files:
        files, label = list(a.files), "--files"
    else:
        files, label, _ = impact.changed_files(ctx.repo, a.base)
    pl = impact.plan(files, data)
    impact.print_plan(pl, label, out)
    fns = []
    all_sc = scenarios.discover(ctx)
    by_id = {}
    for sid in pl["scenarios"]:
        for sc in all_sc:
            if sc.id == sid:
                by_id.setdefault(sc.tier, []).append(sc)

    def merged(tier, tags, **kw):
        sel = scenarios.select(all_sc, ctx, tier=tier, tags=tags, filters=list(a.filter or []), **kw) if tags else []
        ids = {s.id for s in sel}
        return sel + [s for s in by_id.get(tier, []) if s.id not in ids]

    for t in pl["tiers"]:
        tags = pl["tags"].get(t, [])
        if t == "static":
            fns.append(lambda: static_tier.run(ctx))
        elif t == "selftest":
            fns.append(lambda: selftest_tier(ctx))
        elif t == "unit":
            fns.append(lambda: unit_tier.run(ctx))
        elif t == "assets":
            fns.append(lambda: assets_tier.run(ctx))
        elif t == "sim":
            fns.append(lambda tags=tags: scenario_tiers.run_sim_tier(ctx, scs=merged("sim", tags)))
        elif t == "client":
            fns.append(lambda tags=tags: scenario_tiers.run_client_tier(ctx, scs=merged("client", tags)))
        elif t == "perf":
            fns.append(lambda tags=tags: scenario_tiers.run_perf_tier(ctx, repeat=a.repeat, tags=[x for x in tags if x != "*"]))
        elif t == "mp":
            fns.append(lambda: scenario_tiers.run_mp_tier(ctx))
    return fns, pl


# --- shot --------------------------------------------------------------------------------------------

def parse_world(spec):
    spec = (spec or "arena").strip()
    if spec.startswith("{"):
        return json.loads(spec)
    kind, _, rest = spec.partition(":")
    if kind == "arena":
        return {"type": "arena"}
    if kind == "planet":
        parts = rest.split(":") if rest else []
        w = {"type": "planet", "planetType": parts[0] if parts else "garden"}
        if len(parts) > 1:
            w["seed"] = int(parts[1])
        return w
    if kind == "instance":
        return {"type": "instance", "name": rest}
    if kind == "ship":
        return {"type": "ship", "species": rest or "human"}
    if kind == "celestial":
        return {"type": "celestial", "coordinate": rest}
    if kind == "dungeon":
        return {"type": "dungeon", "dungeon": rest}
    raise ValueError("unknown world spec %r" % spec)


def parse_spawn(s):
    s = s.strip()
    if s.startswith("{"):
        return json.loads(s)
    what, _, pos = s.partition("@")
    kind, _, name = what.partition(":")
    d = {"kind": kind, "type": name}
    if kind == "npc" and ":" in name:
        d["species"], d["type"] = name.split(":", 1)
    if pos:
        d["position"] = [float(x) for x in pos.split(",")]
    return d


def shot_tier(ctx):
    a = ctx.args
    sid = "client/tools/shot"
    sc = next((s for s in scenarios.discover(ctx) if s.id == sid), None)
    tier = TierResult("shot", "screenshot tool")
    if sc is None:
        tier.add(CaseResult("shot", sid, "missing",
                            error="scenario /sbtest/scenarios/client/tools/shot.lua not found in %s" % ctx.repo))
        return tier.finish()
    world = parse_world(a.world)
    params = {"world": world, "name": a.name, "hideUI": bool(a.hide_ui)}
    if a.pos:
        params["position"] = [float(x) for x in a.pos.split(",")]
    if a.zoom is not None:
        params["zoom"] = a.zoom
    if a.spawn:
        params["spawn"] = [parse_spawn(s) for s in a.spawn]
    if a.delay is not None:
        params["delay"] = a.delay
    if a.count:
        params["count"] = a.count
    if a.interval:
        params["interval"] = a.interval
    params = runner.run_params(ctx, params)  # --param overrides/extends
    w, h = (int(x) for x in a.size.lower().split("x"))
    c = runner.run_client(ctx, sc, tier="shot", params=params, world=world, window_size=[w, h])
    c.rerun = " ".join(runner._q(x) for x in [ctx.sbtest_cmd()] + sys.argv[1:])
    tier.add(c)
    return tier.finish()


# --- main ----------------------------------------------------------------------------------------------

def run_tiers(ctx, command, fns, argv, out, extra=None):
    started = time.time()
    tiers = []
    interrupted = False
    try:
        for fn in fns:
            t = fn()
            tiers.append(t)
            util.out("%s %s %s %s" % (report.status_colored(t.status), t.title, util.fmt_secs(t.seconds),
                                      util.dim(str(t.counts()))))
            for n in t.notes:
                if n.startswith("NOTICE") or "no " in n[:4]:
                    util.out("    " + util.yellow(n))
            if ctx.fail_fast and t.status == "fail":
                break
    except KeyboardInterrupt:
        interrupted = True
        procrun.kill_all()
        util.err("interrupted: killed running engine processes")
    rep = report.build(ctx, command, argv, tiers, started, extra)
    if interrupted:
        rep["verdict"], rep["exitCode"] = "INTERRUPTED", 130
    report.write(ctx, rep)
    report.print_console(rep, out)
    if ctx.args.json:
        print(json.dumps(rep, indent=2, default=str))
    return rep


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    ap = build_parser()
    args = ap.parse_args(argv)
    if not args.command:
        ap.print_help()
        return 2
    util.set_quiet(bool(getattr(args, "json", False)))
    out = util.out
    if args.command == "soak" and not args.timeout_scale:
        args.timeout_scale = 10.0
    try:
        ctx = context.Context(args)
    except context.SetupError as e:
        util.err("sbtest: %s" % e)
        return 2
    signal.signal(signal.SIGTERM, lambda *a: (procrun.kill_all(), sys.exit(143)))
    cmd = args.command
    try:
        if cmd == "list":
            scs = scenarios.discover(ctx)
            tags = _tags_arg(ctx)
            special = tuple(scenarios.SPECIAL_TAGS) if args.all else ()
            sel = scenarios.select(scs, ctx, tier=args.tier, tags=tags, filters=args.filter or [],
                                   include_special=special)
            if args.json:
                print(json.dumps([s.to_json() for s in sel], indent=2))
            else:
                for s in sel:
                    flags = (" slow" if s.slow else "") + (" player" if s.player else "")
                    out("%-46s %-6s %-30s %s%s" % (s.id, s.tier, ",".join(s.tags), s.description[:60], util.dim(flags)))
                    for p in s.problems:
                        out("    " + util.yellow("header problem: " + p))
                out(util.dim("%d scenarios (%d discovered)" % (len(sel), len(scs))))
            return 0
        if cmd == "doctor":
            return doctor.run(ctx, out)
        if cmd == "build":
            return build.run(ctx, args, out)
        if cmd == "baseline":
            return baseline.run(ctx, args, out)
        if cmd == "calibrate":
            ctx.new_run(cmd)
            return calibrate.run(ctx, args, out)
        if cmd == "report":
            rep, d = report.load(ctx, args.run)
            if args.json:
                print(json.dumps(rep, indent=2))
            elif args.md:
                with open(os.path.join(d, "summary.md")) as f:
                    print(f.read())
            else:
                for t in rep["tiers"]:
                    out("%s %s %s" % (report.status_colored(t["status"]), t["title"], util.fmt_secs(t.get("seconds"))))
                    for c in t["cases"]:
                        out(report.case_line(CaseResult.from_json(c)))
                report.print_console(rep, out)
            return rep.get("exitCode", 0)
        if cmd == "changed":
            fns, pl = changed_tiers(ctx, out)
            if args.dry_run:
                return 0
            ctx.new_run(cmd)
            rep = run_tiers(ctx, cmd, fns, argv, out, {"impact": pl})
            return rep["exitCode"]
        if cmd == "shot":
            ctx.new_run(cmd)
            rep = run_tiers(ctx, cmd, [lambda: shot_tier(ctx)], argv, out)
            shots = []
            for t in rep["tiers"]:
                for c in t["cases"]:
                    for art in c.get("artifacts") or []:
                        p = art.get("path")
                        if p and not os.path.isabs(p):
                            p = os.path.join(c.get("outDir") or "", p)
                        if p and p.lower().endswith(".png"):
                            shots.append(p)
            for p in shots:
                print(p, file=sys.stderr if args.json else sys.stdout)
            if not shots and rep["exitCode"] == 0:
                out(util.yellow("shot: scenario passed but registered no PNG artifacts"))
            return rep["exitCode"]
        ctx.new_run(cmd)
        rep = run_tiers(ctx, cmd, tiers_for(ctx, cmd), argv, out)
        return rep["exitCode"]
    except context.SetupError as e:
        util.err("sbtest: %s" % e)
        return 2
    except KeyboardInterrupt:
        procrun.kill_all()
        return 130
