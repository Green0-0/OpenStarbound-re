"""`sbtest doctor`: environment checks with actionable messages."""
import glob
import os
import shutil
import subprocess
import sys
import time

from . import scenarios, util

BINARIES = [("starbound", True, "client (client/shot/mp tiers)"), ("starbound_server", False, "dedicated server (mp tier)"),
            ("core_tests", True, "unit tier"), ("game_tests", True, "unit tier"),
            ("sbtest_tool", True, "assets/sim tiers and check-lua"), ("asset_unpacker", False, "vanilla asset cache")]


def run(ctx, out):
    problems = 0
    warnings = 0

    def ok(msg):
        out("  %s %s" % (util.green("ok  "), msg))

    def warn(msg):
        nonlocal warnings
        warnings += 1
        out("  %s %s" % (util.yellow("warn"), msg))

    def bad(msg):
        nonlocal problems
        problems += 1
        out("  %s %s" % (util.red("FAIL"), msg))

    out("tree: %s\ndist: %s\nprofile: %s\nworkspace: %s" % (ctx.repo, ctx.dist, ctx.profile_name, ctx.workspace))
    out("python:")
    ok("python %s" % sys.version.split()[0]) if sys.version_info >= (3, 8) else bad("python >= 3.8 required")
    for mod in ("numpy", "PIL"):
        try:
            m = __import__(mod)
            ok("%s %s" % (mod, getattr(m, "__version__", "")))
        except ImportError:
            bad("%s missing (visual diff needs numpy + Pillow)" % mod)

    out("binaries:")
    newest_src = _newest_source(ctx.repo)
    for name, required, why in BINARIES:
        p = os.path.join(ctx.dist, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            age = ""
            if newest_src and os.path.getmtime(p) < newest_src[0] - 1:
                age = util.yellow(" (older than %s: rebuild with `sbtest build`?)" % os.path.relpath(newest_src[1], ctx.repo))
            ok("%s%s" % (name, age))
        elif required:
            bad("%s missing in %s (needed for %s)" % (name, ctx.dist, why))
        else:
            warn("%s missing (%s)" % (name, why))

    out("assets:")
    pak = os.path.join(ctx.repo, "assets", "packed.pak")
    if os.path.exists(pak):
        ok("assets/packed.pak -> %s (%d MB)" % (os.path.realpath(pak), os.path.getsize(pak) // 2 ** 20))
    elif os.path.islink(pak):
        bad("assets/packed.pak is a dangling symlink -> %s" % os.readlink(pak))
    else:
        bad("assets/packed.pak missing: symlink the vanilla packed.pak there")
    for d, what in (("assets/opensb", "OpenStarbound assets"), ("testing/assets/_metadata", "sbtest asset source")):
        (ok if os.path.exists(os.path.join(ctx.repo, d)) else bad)("%s (%s)" % (d, what))
    lib = os.path.join(ctx.repo, "testing", "assets", "sbtest", "lua", "sbtest.lua")
    (ok if os.path.exists(lib) else bad)("testing/assets/sbtest/lua/sbtest.lua")
    cache = os.path.join(ctx.workspace, ".cache", "unpacked-vanilla")
    (ok if os.path.isdir(cache) else warn)("unpacked vanilla cache %s (static patch-target check)" % cache)

    out("profiles:")
    for name in sorted(ctx.profiles):
        missing = [d for k in ("assetDirectories", "assetSources", "lintDirs") for d in ctx.profile_list(k, name)
                   if not os.path.exists(d)]
        if missing:
            (bad if name == ctx.profile_name else warn)("%s: missing %s" % (name, ", ".join(missing)))
        else:
            ok("%s: %s" % (name, ctx.profiles[name].get("description", "")))

    out("scenarios:")
    scs = scenarios.discover(ctx)
    probs = [(s.id, p) for s in scs for p in s.problems]
    by_tier = {}
    for s in scs:
        by_tier[s.tier] = by_tier.get(s.tier, 0) + 1
    ok("%d scenarios %s" % (len(scs), by_tier)) if scs else warn("no scenarios under testing/assets/sbtest/scenarios")
    for sid, p in probs[:20]:
        bad("%s: %s" % (sid, p))

    out("machine:")
    mi = util.meminfo()
    ok("%d cores, MemTotal %d MB, MemAvailable %d MB" % (os.cpu_count() or 0, mi.get("MemTotal", 0), mi.get("MemAvailable", 0)))
    ok("default -j: sim %d (~%d MB/process for profile %s), client %d" % (
        ctx.default_jobs("sim"), ctx.memory_per_process_mb("sim"), ctx.profile_name, ctx.default_jobs("client")))
    if mi.get("MemAvailable", 0) < ctx.memory_per_process_mb("sim") + 1500:
        warn("low MemAvailable right now: runs will be throttled to fewer parallel processes")
    rnodes = glob.glob("/dev/dri/renderD*")
    (ok if rnodes else warn)("GPU render nodes: %s (client tier uses SDL_VIDEODRIVER=offscreen + EGL/GL)" % (", ".join(rnodes) or "none"))
    if shutil.which("glxinfo") and os.environ.get("DISPLAY"):
        try:
            r = subprocess.run(["glxinfo", "-B"], capture_output=True, text=True, timeout=10)
            for line in r.stdout.splitlines():
                if "OpenGL renderer" in line or "OpenGL core profile version" in line:
                    ok(line.strip())
        except (OSError, subprocess.TimeoutExpired):
            pass
    if getattr(ctx.args, "offscreen", False):
        _offscreen_probe(ctx, ok, bad)
    else:
        out("  (pass --offscreen to launch dist/starbound offscreen for a 20 s smoke probe)")
    (ok if shutil.which("luac5.4") else warn)("luac5.4 (static Lua fallback when sbtest_tool is absent)")
    (ok if shutil.which("git") else warn)("git (for `sbtest changed`)")
    st = os.statvfs(os.path.dirname(ctx.out_root) if not os.path.exists(ctx.out_root) else ctx.out_root)
    free_gb = st.f_bavail * st.f_frsize / 2 ** 30
    (ok if free_gb > 5 else warn)("%.1f GB free for testing/out" % free_gb)
    out("")
    if problems:
        out(util.red("doctor: %d problems, %d warnings" % (problems, warnings)))
        return 1
    out(util.green("doctor: OK") + (" (%d warnings)" % warnings if warnings else ""))
    return 0


def _newest_source(repo):
    best = None
    src = os.path.join(repo, "source")
    for dp, dn, fn in os.walk(src):
        dn[:] = [d for d in dn if d not in ("extern", "vcpkg_installed", "out", ".git")]
        for f in fn:
            if f.endswith((".cpp", ".hpp", ".h", ".c")):
                p = os.path.join(dp, f)
                try:
                    m = os.path.getmtime(p)
                except OSError:
                    continue
                if best is None or m > best[0]:
                    best = (m, p)
    return best


def _offscreen_probe(ctx, ok, bad):
    """Launch the client offscreen (no test mode) for a few seconds and see if it renders."""
    from . import procrun
    exe = ctx.binary("starbound")
    if not exe:
        bad("offscreen probe: dist/starbound missing")
        return
    d = os.path.join(ctx.out_root, "doctor-probe")
    os.makedirs(d, exist_ok=True)
    boot = ctx.bootconfig(d)
    p = procrun.run([exe, "-bootconfig", boot], cwd=ctx.dist, timeout=25,
                    env={"SDL_VIDEODRIVER": "offscreen", "SDL_AUDIODRIVER": "dummy"},
                    output_path=os.path.join(d, "stdout.txt"))
    logs = procrun.log_files(d)
    text = "\n".join(util.tail_file(logs[0], 400)) if logs else ""
    if p.crashed:
        bad("offscreen probe crashed (%s); see %s" % (p.describe(), d))
    elif "OpenGL" in text or "Renderer" in text or p.timed_out:
        ok("offscreen probe: client started and ran %.0fs (log %s)" % (p.wall, logs[0] if logs else d))
    else:
        bad("offscreen probe: unexpected exit (%s); see %s" % (p.describe(), d))
