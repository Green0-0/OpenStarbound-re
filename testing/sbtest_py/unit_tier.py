"""Tier 1: gtest binaries (core_tests, game_tests) with per-test timeouts, crash/hang
recovery (resume after the bad test) and a known-failing/skip list
(testing/baselines/unit_known.json)."""
import fnmatch
import os
import re

from . import procrun, util
from .results import CaseResult, TierResult

LINE_RX = re.compile(r"^\[\s*(RUN|OK|FAILED|SKIPPED)\s*\]\s+(\S+?)(?:\s+\((\d+) ms\))?\s*$")


def load_known(ctx):
    data = util.read_json(os.path.join(ctx.testing, "baselines", "unit_known.json"), {}) or {}

    def norm(lst):
        out = []
        for e in lst or []:
            if isinstance(e, str):
                out.append({"test": e, "reason": ""})
            elif isinstance(e, dict) and e.get("test"):
                out.append(e)
        return out
    return ({k: norm(v) for k, v in (data.get("skip") or {}).items()},
            {k: norm(v) for k, v in (data.get("knownFail") or {}).items()})


def _match(name, entries):
    for e in entries:
        if fnmatch.fnmatchcase(name, e["test"]):
            return e
    return None


class GtestStream:
    """Incremental parser of gtest stdout (works even when the process is killed)."""

    def __init__(self, path):
        self.path = path
        self.pos = 0
        self.buf = ""
        self.current = None
        self.current_start = None
        self.current_lines = []
        self.done = {}  # name -> dict(status, ms, output)

    def feed(self, now):
        try:
            with open(self.path, "rb") as f:
                f.seek(self.pos)
                chunk = f.read()
                self.pos = f.tell()
        except OSError:
            return
        if not chunk:
            return
        self.buf += chunk.decode("utf-8", errors="replace")
        lines = self.buf.split("\n")
        self.buf = lines.pop()
        for line in lines:
            m = LINE_RX.match(line.rstrip())
            if m:
                kind, name, ms = m.group(1), m.group(2), m.group(3)
                if kind == "RUN":
                    self.current, self.current_start, self.current_lines = name, now, []
                    continue
                if name == self.current and (ms is not None or kind == "SKIPPED"):
                    self.done[name] = {"status": {"OK": "pass", "FAILED": "fail", "SKIPPED": "skip"}[kind],
                                       "ms": int(ms) if ms else 0, "output": self.current_lines[-60:]}
                    self.current = None
                    continue
            if self.current:
                self.current_lines.append(line.rstrip()[:500])


def run_binary(ctx, tier, name, skip, known, extra_filter=None, per_test=120.0, total=900.0):
    exe = ctx.binary(name)
    if not exe:
        tier.add(CaseResult("unit", name, "missing", error="dist/%s not built" % name))
        return
    out_dir = ctx.case_dir("unit", name)
    needs_boot = name != "core_tests"
    boot = ctx.bootconfig(out_dir) if needs_boot else None
    skipped_patterns = [e["test"] for e in skip]
    excluded = []  # tests excluded after a hang/crash
    all_done = {}
    attempts = 0
    wall = 0.0
    while True:
        attempts += 1
        neg = skipped_patterns + list(all_done) + excluded
        filt = (extra_filter or "*") + ("-" + ":".join(neg) if neg else "")
        stdout = os.path.join(out_dir, "stdout%s.txt" % ("" if attempts == 1 else attempts))
        cmd = [exe] + (["-bootconfig", boot] if boot else []) + [
            "--gtest_filter=" + filt, "--gtest_output=json:" + os.path.join(out_dir, "gtest%d.json" % attempts)]
        stream = GtestStream(stdout)
        state = {"t": 0.0}

        def watchdog(elapsed):
            stream.feed(elapsed)
            if stream.current and elapsed - stream.current_start > per_test * ctx.timeout_scale:
                return "test %s exceeded per-test timeout %.0fs" % (stream.current, per_test * ctx.timeout_scale)
            return None

        proc = procrun.run(cmd, cwd=ctx.dist, timeout=total * ctx.timeout_scale - wall, output_path=stdout,
                           watchdog=watchdog, env={"SBTEST": "1"})
        wall += proc.wall
        if needs_boot:
            ctx.record_memory("sim", proc.peak_rss_mb)  # game_tests loads the full assets like sbtest_tool
        stream.feed(proc.wall + 1e9)
        all_done.update(stream.done)
        bad = stream.current
        if bad:  # hung or crashed inside a test: record it and resume after it
            if proc.killed_reason:
                st, msg = "timeout", proc.killed_reason
            elif proc.timed_out:
                st, msg = "timeout", "binary wall-clock limit hit while running %s" % bad
            else:
                st, msg = "crash", "%s while running %s" % (proc.describe(), bad)
            all_done[bad] = {"status": st, "ms": 0, "output": stream.current_lines[-60:], "error": msg,
                             "stack": procrun.extract_stack(util.tail_file(stdout, 300))}
            excluded.append(bad)
            if attempts <= 4 and not proc.timed_out:
                continue
        elif proc.crashed or proc.timed_out:
            c = tier.add(CaseResult("unit", name, "crash" if proc.crashed else "timeout",
                                    error="%s outside any test (startup/teardown)" % proc.describe(),
                                    outDir=out_dir))
            c.extra["logTail"] = util.tail_file(stdout, 40)
            c.extra["stackTrace"] = procrun.extract_stack(util.tail_file(stdout, 300))
        break

    counts = {}
    for tname, info in sorted(all_done.items()):
        st = info["status"]
        k = _match(tname, known)
        rerun = "%s unit --only %s --gtest-filter %s" % (ctx.sbtest_cmd(), name, tname)
        if k and st in ("fail",):
            st = "known"
        case = CaseResult("unit", "%s/%s" % (name, tname), st, wallSeconds=info["ms"] / 1000.0, outDir=out_dir,
                          rerun=rerun + (" " + " ".join(ctx.dist_flag()) if ctx.dist_flag() else ""))
        if st in ("fail", "crash", "timeout", "known"):
            case.error = info.get("error") or _first_failure(info["output"])
            case.checks = _failure_checks(info["output"])
            case.extra["output"] = info["output"][-40:]
            if info.get("stack"):
                case.extra["stackTrace"] = info["stack"]
            if k:
                case.notes.append("known failure: %s" % k.get("reason", ""))
        elif k and st == "pass":
            case.notes.append("listed as knownFail in baselines/unit_known.json but PASSED: remove the entry")
        counts[st] = counts.get(st, 0) + 1
        if st != "pass" or k:
            tier.add(case)
    summary = CaseResult("unit", "%s (summary)" % name, "pass", wallSeconds=round(wall, 2), outDir=out_dir,
                         metrics={"tests": len(all_done), **counts})
    if skip:
        summary.notes.append("skipped by baseline: " + ", ".join("%s (%s)" % (e["test"], e.get("reason", "")[:80]) for e in skip))
    if excluded:
        summary.notes.append("resumed after hung/crashed tests: " + ", ".join(excluded))
    if not all_done:
        summary.status = "error"
        summary.error = "no tests ran; see %s" % os.path.join(out_dir, "stdout.txt")
    tier.add(summary)
    tier.notes.append("%s: %d tests, %s in %s" % (name, len(all_done), counts, util.fmt_secs(wall)))


def _first_failure(lines):
    for i, l in enumerate(lines):
        if "Failure" in l or "Error was logged" in l:
            return " | ".join(x.strip() for x in lines[i:i + 4])
    return lines[-1] if lines else None


def _failure_checks(lines):
    checks = []
    i = 0
    while i < len(lines):
        l = lines[i]
        if l.endswith(": Failure") or "Failure" in l.split(":")[-1:]:
            loc = l[:-len(": Failure")] if l.endswith(": Failure") else l
            msg = []
            j = i + 1
            while j < len(lines) and not lines[j].endswith(": Failure") and len(msg) < 6:
                msg.append(lines[j].strip())
                j += 1
            checks.append({"name": os.path.basename(loc), "ok": False, "msg": " | ".join(m for m in msg if m)})
            i = j
        else:
            i += 1
        if len(checks) >= 20:
            break
    return checks


def run(ctx, binaries=("core_tests", "game_tests"), gtest_filter=None, use_known=True, per_test=120.0):
    tier = TierResult("unit", "Tier 1: gtest unit tests")
    skip, known = load_known(ctx) if use_known else ({}, {})
    for b in binaries:
        run_binary(ctx, tier, b, skip.get(b, []), known.get(b, []), extra_filter=gtest_filter, per_test=per_test)
    return tier.finish()
