"""Scenario execution (sim, client, mp, soak hosts) and the memory-aware parallel scheduler."""
import json
import os
import random
import socket
import threading
import time

from . import procrun, util
from .results import CaseResult, FAILING

STDOUT_NAME = "stdout.txt"


# --- seed / params --------------------------------------------------------------------

def run_seed(ctx):
    s = getattr(ctx.args, "seed", None)
    if s in (None, ""):
        return 1234
    if str(s).lower() == "random":
        if not hasattr(ctx, "_random_seed"):
            ctx._random_seed = random.randint(1, 2 ** 31 - 1)
        return ctx._random_seed
    return int(s)


def run_params(ctx, extra=None):
    params = {}
    for kv in getattr(ctx.args, "param", None) or []:
        if "=" not in kv:
            raise ValueError("--param expects k=v, got %r" % kv)
        k, v = kv.split("=", 1)
        params[k.strip()] = util.parse_param_value(v)
    params.update(extra or {})
    return params


def wall_timeout(ctx, sc, host):
    if sc.wall_timeout:
        return sc.wall_timeout * ctx.timeout_scale
    startup = ctx.startup_seconds() + (60 if host != "sim" else 20)
    return (startup + sc.timeout / 60.0 * 2.0 + 10) * ctx.timeout_scale


def tick_timeout(ctx, sc):
    return int(sc.timeout * max(1.0, ctx.timeout_scale))


# --- result reading -------------------------------------------------------------------

def read_events(out_dir):
    ev = []
    try:
        with open(os.path.join(out_dir, "events.jsonl"), "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if line:
                    try:
                        ev.append(json.loads(line))
                    except ValueError:
                        pass
    except OSError:
        pass
    return ev


def partial_from_events(events):
    checks, metrics, artifacts, log = [], {}, [], []
    for e in events:
        t = e.get("type")
        if t == "check":
            checks.append({k: e.get(k) for k in ("name", "ok", "msg", "tick")})
        elif t == "metric":
            metrics[e.get("name")] = e.get("value")
        elif t == "artifact":
            artifacts.append({"type": e.get("kind") or e.get("artifactType"), "name": e.get("name"), "path": e.get("path")})
        elif t == "log":
            log.append(e.get("msg"))
    return checks, metrics, artifacts, log


def finalize_case(ctx, case, out_dir, proc, host):
    """Merge result.json / events / process outcome into case (crash vs timeout classification)."""
    rpath = os.path.join(out_dir, "result.json")
    result = util.read_json(rpath)
    stdout_lines = util.tail_file(os.path.join(out_dir, STDOUT_NAME), 200)
    logs = procrun.log_files(out_dir)
    case.extra["engineLog"] = procrun.scan_engine_logs(logs)
    case.extra["peakRssMB"] = round(proc.peak_rss_mb, 1)
    case.extra["exit"] = proc.describe()
    ctx.record_memory(host, proc.peak_rss_mb)
    if isinstance(result, dict) and result.get("status"):
        case.status = result.get("status")
        case.checks = result.get("checks") or []
        case.metrics = result.get("metrics") or {}
        case.artifacts = result.get("artifacts") or []
        case.error = result.get("error")
        for k in ("ticks", "seed", "log"):
            if k in result:
                case.extra[k] = result[k]
        if result.get("engineLog"):
            case.extra["engineLog"].update({"host": result["engineLog"]})
        if proc.crashed:
            case.notes.append("process %s after writing result (status was %s)" % (proc.describe(), case.status))
            case.status = "crash"
        elif proc.timed_out:
            case.notes.append("wrote result but did not exit; killed after wall-clock timeout")
            if case.status == "pass":
                case.status = "timeout"
    else:
        checks, metrics, artifacts, log = partial_from_events(read_events(out_dir))
        case.checks, case.metrics, case.artifacts = checks, metrics, artifacts
        if log:
            case.extra["log"] = log
        if proc.timed_out:
            case.status = "timeout"
            case.error = "wall-clock timeout after %.0fs (no result.json)" % proc.wall
        elif proc.killed_reason:
            case.status = "error"
            case.error = proc.killed_reason
        elif proc.returncode == 3:
            case.status = "error"
            case.error = "setup error (exit 3): bad args or world failed to build"
        elif proc.returncode in (0, 1, 2):
            case.status = "error"
            case.error = "host exited with %s but wrote no result.json" % proc.returncode
        else:
            case.status = "crash"
            case.error = "process %s without result.json" % proc.describe()
    if case.status in FAILING:
        tail_src = logs[0] if logs else None
        case.extra["logTail"] = util.tail_file(tail_src, 40) if tail_src else stdout_lines[-40:]
        if case.status in ("crash", "timeout", "error"):
            log_lines = []
            for lp in logs:
                log_lines += util.tail_file(lp, 400)
            stack = procrun.extract_stack(stdout_lines + log_lines)
            if stack:
                case.extra["stackTrace"] = stack
    case.wallSeconds = round(proc.wall, 2)
    case.outDir = out_dir
    return case


# --- hosts ------------------------------------------------------------------------------

def rerun_cmd(ctx, command, sc, seed):
    parts = [ctx.sbtest_cmd(), command, "--filter", sc.id, "--seed", str(seed)] + ctx.dist_flag()
    for kv in getattr(ctx.args, "param", None) or []:
        parts += ["--param", kv]
    return " ".join(_q(p) for p in parts)


def _q(s):
    s = str(s)
    return s if s and all(c.isalnum() or c in "/._-=:,+" for c in s) else "'" + s.replace("'", "'\\''") + "'"


def run_sim(ctx, sc, tier="sim", seed=None, params=None, extra_args=(), series_every=None):
    seed = run_seed(ctx) if seed is None else seed
    params = run_params(ctx) if params is None else params
    out_dir = ctx.case_dir(tier, sc.id)
    case = CaseResult(tier, sc.id, "error", rerun=rerun_cmd(ctx, tier if tier != "quick" else "sim", sc, seed))
    case.extra["seed"] = seed
    tool = ctx.binary("sbtest_tool")
    if not tool:
        case.status = "missing"
        case.error = "dist/sbtest_tool not built (%s)" % ctx.dist
        case.outDir = out_dir
        return case
    boot = ctx.bootconfig(out_dir)
    cmd = [tool, "sim", "-bootconfig", boot, "--scenario", sc.asset_path, "--out", out_dir,
           "--seed", str(seed), "--timeout", str(tick_timeout(ctx, sc))]
    for k, v in params.items():
        cmd += ["--param", "%s=%s" % (k, v if isinstance(v, str) else json.dumps(v))]
    cmd += list(extra_args)
    util.write_json(os.path.join(out_dir, "cmd.json"), {"cmd": cmd, "cwd": ctx.dist})
    proc = procrun.run(cmd, cwd=ctx.dist, env={"SBTEST": "1"}, timeout=wall_timeout(ctx, sc, "sim"),
                       output_path=os.path.join(out_dir, STDOUT_NAME), series_every=series_every)
    finalize_case(ctx, case, out_dir, proc, "sim")
    if series_every:
        case.extra["rssSeries"] = proc.rss_series
    ctx.cleanup_case(out_dir, case.failed)
    return case


def client_env(ctx, cfg_path):
    env = {"SBTEST": "1", "SBTEST_CLIENT_CONFIG": cfg_path, "SDL_AUDIODRIVER": "dummy"}
    if not getattr(ctx.args, "window", False):
        env["SDL_VIDEODRIVER"] = "offscreen"
    return env


def run_client(ctx, sc, tier="client", seed=None, params=None, world=None, window_size=None,
               server=None, client_index=0, out_dir=None, series_every=None):
    seed = run_seed(ctx) if seed is None else seed
    params = run_params(ctx) if params is None else params
    out_dir = out_dir or ctx.case_dir(tier, sc.id)
    case = CaseResult(tier, sc.id, "error", rerun=rerun_cmd(ctx, tier, sc, seed))
    case.extra["seed"] = seed
    exe = ctx.binary("starbound")
    if not exe:
        case.status = "missing"
        case.error = "dist/starbound not built"
        case.outDir = out_dir
        return case
    boot = ctx.bootconfig(out_dir)
    cfg = {"scenario": sc.asset_path, "seed": seed, "params": params, "outDir": out_dir,
           "timeout": tick_timeout(ctx, sc), "windowSize": window_size or [1280, 720],
           "player": {}, "world": world or {}}
    if server:
        cfg["server"] = server
        cfg["clientIndex"] = client_index
    cfg_path = os.path.join(out_dir, "client_config.json")
    util.write_json(cfg_path, cfg)
    cmd = [exe, "-bootconfig", boot]
    util.write_json(os.path.join(out_dir, "cmd.json"), {"cmd": cmd, "cwd": ctx.dist, "env": client_env(ctx, cfg_path)})
    proc = procrun.run(cmd, cwd=ctx.dist, env=client_env(ctx, cfg_path), timeout=wall_timeout(ctx, sc, "client"),
                       output_path=os.path.join(out_dir, STDOUT_NAME), series_every=series_every)
    finalize_case(ctx, case, out_dir, proc, "client")
    if series_every:
        case.extra["rssSeries"] = proc.rss_series
    ctx.cleanup_case(out_dir, case.failed)
    return case


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def run_mp(ctx, sc, tier="mp"):
    """Dedicated server + N clients. Clients get {server:{address,port}, clientIndex} in
    SBTEST_CLIENT_CONFIG (runner extension to DESIGN.md section 9; the client host must honour it)."""
    seed = run_seed(ctx)
    out_dir = ctx.case_dir(tier, sc.id)
    case = CaseResult(tier, sc.id, "error", rerun=rerun_cmd(ctx, tier, sc, seed))
    server_exe, client_exe = ctx.binary("starbound_server"), ctx.binary("starbound")
    if not server_exe or not client_exe:
        case.status, case.error, case.outDir = "missing", "dist/starbound_server or dist/starbound missing", out_dir
        return case
    sdir = os.path.join(out_dir, "server")
    os.makedirs(sdir, exist_ok=True)
    port = free_port()
    boot = ctx.bootconfig(sdir, {"gameServerPort": port, "gameServerBind": "127.0.0.1",
                                 "queryServerPort": free_port(), "runQueryServer": False, "runRconServer": False})
    stop = threading.Event()
    sres = {}

    def server_thread():
        sres["proc"] = procrun.run([server_exe, "-bootconfig", boot], cwd=ctx.dist, env={"SBTEST": "1"},
                                   timeout=wall_timeout(ctx, sc, "client") + 120,
                                   output_path=os.path.join(sdir, STDOUT_NAME),
                                   watchdog=lambda e: "test finished" if stop.is_set() else None)

    th = threading.Thread(target=server_thread, daemon=True)
    th.start()
    deadline = time.time() + 60 * ctx.timeout_scale
    up = False
    while time.time() < deadline and th.is_alive():
        try:
            socket.create_connection(("127.0.0.1", port), timeout=1).close()
            up = True
            break
        except OSError:
            time.sleep(0.5)
    if not up:
        stop.set()
        th.join()
        case.status = "crash" if not th.is_alive() and sres.get("proc") and sres["proc"].crashed else "error"
        case.error = "dedicated server did not start listening on port %d" % port
        case.extra["logTail"] = util.tail_file(os.path.join(sdir, STDOUT_NAME), 40)
        case.outDir = out_dir
        return case
    results = [None] * sc.clients
    threads = []
    for i in range(sc.clients):
        cdir = os.path.join(out_dir, "client%d" % i)
        os.makedirs(cdir, exist_ok=True)

        def go(i=i, cdir=cdir):
            results[i] = run_client(ctx, sc, tier=tier, seed=seed, out_dir=cdir, client_index=i,
                                    server={"address": "127.0.0.1", "port": port})
        t = threading.Thread(target=go)
        t.start()
        threads.append(t)
        time.sleep(2)
    for t in threads:
        t.join()
    stop.set()
    th.join()
    sp = sres.get("proc")
    order = ["crash", "error", "timeout", "fail", "missing", "skip", "pass"]
    worst = min((r.status for r in results), key=lambda s: order.index(s) if s in order else 0)
    case.status = worst
    case.checks = [dict(c, name="client%d.%s" % (i, c.get("name"))) for i, r in enumerate(results) for c in r.checks]
    case.metrics = {("client%d.%s" % (i, k)): v for i, r in enumerate(results) for k, v in r.metrics.items()}
    case.artifacts = [dict(a, path=os.path.join("client%d" % i, a.get("path") or "")) for i, r in enumerate(results) for a in r.artifacts]
    case.error = "; ".join("client%d: %s" % (i, r.error) for i, r in enumerate(results) if r.error) or None
    case.extra["clients"] = [r.to_json() for r in results]
    case.extra["server"] = {"engineLog": procrun.scan_engine_logs(procrun.log_files(sdir)),
                            "exit": sp.describe() if sp else None}
    if sp and sp.crashed:
        case.status = "crash"
        case.notes.append("dedicated server %s" % sp.describe())
        case.extra["stackTrace"] = procrun.extract_stack(util.tail_file(os.path.join(sdir, STDOUT_NAME), 300))
    case.wallSeconds = round(max((r.wallSeconds or 0) for r in results), 2)
    case.outDir = out_dir
    return case


# --- scheduler ------------------------------------------------------------------------------

class Scheduler:
    """Runs fn(item) for items with at most `jobs` in flight and a RAM gate: a new engine
    process only starts while MemAvailable stays above its expected footprint + reserve
    (always allowed when nothing is running, so progress is guaranteed)."""

    def __init__(self, ctx, jobs, mem_per_job_mb, reserve_mb=None, on_done=None):
        if reserve_mb is None:  # RAM kept free for the desktop / other agents' builds
            reserve_mb = float(os.environ.get("SBTEST_MEM_RESERVE_MB", 1500))
        self.ctx = ctx
        self.jobs = max(1, jobs)
        self.mem = mem_per_job_mb
        self.reserve = reserve_mb
        self.on_done = on_done
        self.stop = False
        self.max_parallel = 0
        self.warmup = 15.0  # seconds before a new process is assumed to have loaded the assets

    def run(self, items, fn):
        results = [None] * len(items)
        lock = threading.Lock()
        cv = threading.Condition(lock)
        state = {"running": 0, "next": 0}
        starts = []

        def can_start():
            if state["running"] >= self.jobs:
                return False
            if state["running"] == 0:
                return True
            # processes started in the last few seconds have not allocated yet
            now = time.time()
            pending = self.mem * sum(1 for t in starts if now - t < self.warmup)
            return util.mem_available_mb() - pending >= self.mem + self.reserve

        def worker(idx):
            try:
                results[idx] = fn(items[idx])
            except Exception as e:  # never lose a case to a runner bug
                import traceback
                results[idx] = CaseResult("runner", str(getattr(items[idx], "id", idx)), "error",
                                          error="runner exception: %s\n%s" % (e, traceback.format_exc()))
            with cv:
                state["running"] -= 1
                if self.on_done:
                    self.on_done(results[idx])
                if self.ctx.fail_fast and results[idx].failed:
                    self.stop = True
                cv.notify_all()

        threads = []
        with cv:
            while state["next"] < len(items):
                if self.stop:
                    break
                if not can_start():
                    cv.wait(timeout=1.0)
                    continue
                idx = state["next"]
                state["next"] += 1
                state["running"] += 1
                starts.append(time.time())
                self.max_parallel = max(self.max_parallel, state["running"])
                t = threading.Thread(target=worker, args=(idx,), daemon=True)
                threads.append(t)
                t.start()
        for t in threads:
            t.join()
        for i, r in enumerate(results):
            if r is None:
                results[i] = CaseResult("runner", getattr(items[i], "id", str(i)), "skip",
                                        error="not run (--fail-fast stopped the run)")
        return results
