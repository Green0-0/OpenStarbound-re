"""Run engine processes isolated in their own process group, with wall-clock timeouts,
peak-RSS sampling, crash classification and log/stack-trace capture."""
import os
import re
import signal
import subprocess
import threading
import time

_running = set()
_lock = threading.Lock()


class ProcResult:
    def __init__(self):
        self.returncode = None
        self.signal = None
        self.timed_out = False
        self.killed_reason = None
        self.wall = 0.0
        self.peak_rss_mb = 0.0
        self.rss_series = []   # [(t, MB)] when sampling a series (soak)
        self.output_path = None
        self.cmd = None

    @property
    def crashed(self):
        """Died from a signal (not ours) or an exit code outside the contract's 0..3."""
        if self.timed_out or self.killed_reason:
            return False
        if self.signal:
            return True
        return self.returncode not in (0, 1, 2, 3)

    def describe(self):
        if self.timed_out:
            return "killed after wall-clock timeout (%.0fs)" % self.wall
        if self.killed_reason:
            return "killed: %s" % self.killed_reason
        if self.signal:
            try:
                name = signal.Signals(self.signal).name
            except ValueError:
                name = str(self.signal)
            return "terminated by signal %s" % name
        return "exit code %s" % self.returncode


def _group_rss_mb(pgid):
    total = 0
    try:
        pids = [p for p in os.listdir("/proc") if p.isdigit()]
    except OSError:
        return 0.0
    for p in pids:
        try:
            if os.getpgid(int(p)) != pgid:
                continue
            with open("/proc/%s/status" % p) as f:
                for line in f:
                    if line.startswith("VmRSS:"):
                        total += int(line.split()[1])
                        break
        except (OSError, ValueError, ProcessLookupError):
            continue
    return total / 1024.0


def _kill_group(pgid, grace=3.0):
    for sig, wait in ((signal.SIGTERM, grace), (signal.SIGKILL, 2.0)):
        try:
            os.killpg(pgid, sig)
        except (ProcessLookupError, PermissionError):
            return
        end = time.time() + wait
        while time.time() < end:
            try:
                os.killpg(pgid, 0)
            except (ProcessLookupError, PermissionError):
                return
            time.sleep(0.1)


def kill_all():
    with _lock:
        groups = list(_running)
    for g in groups:
        _kill_group(g, grace=1.0)


def run(cmd, cwd=None, env=None, timeout=None, output_path=None, watchdog=None, poll=0.25,
        series_every=None):
    """Run cmd; stdout+stderr -> output_path. watchdog(elapsed) may return a kill reason string."""
    res = ProcResult()
    res.cmd = list(cmd)
    res.output_path = output_path
    full_env = dict(os.environ)
    full_env.update(env or {})
    out = open(output_path, "wb") if output_path else subprocess.DEVNULL
    t0 = time.time()
    try:
        proc = subprocess.Popen(cmd, cwd=cwd, env=full_env, stdout=out, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        if output_path:
            out.write(("failed to start: %s\n" % e).encode())
            out.close()
        res.returncode = 127
        res.killed_reason = "failed to start: %s" % e
        return res
    pgid = proc.pid
    with _lock:
        _running.add(pgid)
    last_sample = 0.0
    last_series = 0.0
    try:
        while True:
            rc = proc.poll()
            elapsed = time.time() - t0
            if rc is not None:
                break
            if elapsed - last_sample >= 1.0:
                last_sample = elapsed
                rss = _group_rss_mb(pgid)
                res.peak_rss_mb = max(res.peak_rss_mb, rss)
                if series_every and elapsed - last_series >= series_every:
                    last_series = elapsed
                    res.rss_series.append((round(elapsed, 1), round(rss, 1)))
            if timeout and elapsed > timeout:
                res.timed_out = True
                _kill_group(pgid)
                break
            if watchdog:
                reason = watchdog(elapsed)
                if reason:
                    res.killed_reason = reason
                    _kill_group(pgid)
                    break
            time.sleep(poll)
        rc = proc.wait()
        # make sure no orphaned children of the group survive
        try:
            os.killpg(pgid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    finally:
        with _lock:
            _running.discard(pgid)
        if output_path:
            out.close()
    res.wall = time.time() - t0
    if rc < 0:
        res.signal = -rc
    res.returncode = rc
    return res


# --- log analysis -------------------------------------------------------------------

_LEVEL_RX = re.compile(r"\[(Error|Warn|Warning)\]")
_STACK_RX = re.compile(r"^\s*(#\d+\s|Stack trace|.*Segmentation fault|.*Aborted|terminate called|"
                       r".*(signal|Signal) \d+|.*Caught signal|.*Fatal Error|.*FatalException|"
                       r".*\(StarException\)|.*Exception\))")


# engine errors that are environment noise in test runs (no Steam/Discord client running)
BENIGN_ERRORS = [re.compile(p) for p in (r"Discord", r"Steam platform services", r"steam_api")]


def scan_engine_logs(paths, max_errors=12):
    """Count [Error]/[Warn] lines over engine logs; return dict with excerpts.
    Errors matching BENIGN_ERRORS are counted as 'ignoredErrors' instead."""
    errors, warnings, excerpts, ignored = 0, 0, [], 0
    for p in paths:
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = _LEVEL_RX.search(line)
                    if not m:
                        continue
                    if m.group(1) == "Error":
                        if any(b.search(line) for b in BENIGN_ERRORS):
                            ignored += 1
                            continue
                        errors += 1
                        if len(excerpts) < max_errors:
                            excerpts.append(line.rstrip()[:400])
                    else:
                        warnings += 1
        except OSError:
            continue
    return {"errors": errors, "warnings": warnings, "ignoredErrors": ignored, "errorExcerpts": excerpts}


def extract_stack(lines, max_lines=40):
    """Pick a stack trace / fatal error block out of output lines."""
    out = []
    for i, line in enumerate(lines):
        if _STACK_RX.match(line):
            out.append(line.rstrip()[:300])
            if len(out) >= max_lines:
                break
    return out


def log_files(out_dir):
    res = []
    try:
        for f in sorted(os.listdir(out_dir)):
            if f.endswith(".log") or re.match(r".*\.log\.\d+$", f):
                res.append(os.path.join(out_dir, f))
    except OSError:
        pass
    return res
