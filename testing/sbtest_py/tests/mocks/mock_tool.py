#!/usr/bin/env python3
"""Mock dist/sbtest_tool implementing DESIGN.md sections 7-9 for runner self-tests.

sim behaviour comes from `--@mock` directives in the scenario file (resolved via the
bootconfig's assetSources), e.g.  --@mock: status=fail sleep=0.5 rss=50 metric:frame_ms=12
status: pass|fail|error|timeout|skip  (writes result.json, exits per section 8)
        crash   (writes some events, then SIGSEGV)      hang (sleeps forever)
        crashafter (writes a pass result then aborts)   setup (exit 3, no result)
"""
import json
import os
import signal
import sys
import time


def arg(name, default=None, args=sys.argv):
    if name in args:
        return args[args.index(name) + 1]
    return default


def directives(scenario, boot):
    cfg = json.load(open(boot))
    for src in cfg.get("assetSources", []):
        p = os.path.join(src, scenario.lstrip("/"))
        if os.path.exists(p):
            d = {}
            for line in open(p):
                if line.startswith("--@mock:"):
                    for tok in line[len("--@mock:"):].split():
                        k, _, v = tok.partition("=")
                        d[k] = v
            return d, cfg
    return None, cfg


def main():
    cmd = sys.argv[1]
    boot = arg("-bootconfig")
    cfg = json.load(open(boot))
    logdir = cfg["logDirectory"]
    with open(os.path.join(logdir, "starbound.log"), "a") as log:
        log.write("[00:00:00.000] [Info] mock %s\n" % cmd)
    if cmd in ("validate-assets", "check-lua"):
        out = arg("--json")
        src = os.environ.get("MOCK_%s" % cmd.upper().replace("-", "_"))
        data = json.load(open(src)) if src else {"errors": []}
        json.dump(data, open(out, "w"))
        sys.exit(1 if data.get("errors") or data.get("failures") else 0)
    if cmd != "sim":
        sys.exit(3)
    scenario, out_dir = arg("--scenario"), arg("--out")
    d, _ = directives(scenario, boot)
    if d is None:
        sys.exit(3)
    rss = int(d.get("rss", "0"))
    ballast = bytearray(rss * 1024 * 1024) if rss else None
    for i in range(0, len(ballast or b""), 4096):
        ballast[i] = 1
    time.sleep(float(d.get("sleep", "0")))
    status = d.get("status", "pass")
    ev = open(os.path.join(out_dir, "events.jsonl"), "w")
    ev.write(json.dumps({"type": "check", "name": "started", "ok": True, "tick": 1}) + "\n")
    ev.flush()
    log = open(os.path.join(logdir, "starbound.log"), "a")
    if d.get("logerror"):
        log.write("[00:00:01.000] [Error] mock engine error: %s\n" % d["logerror"])
        log.flush()
    if status == "hang":
        time.sleep(3600)
    if status == "setup":
        sys.exit(3)
    if status == "crash":
        log.write("[00:00:02.000] [Error] Fatal Exception caught: (MockException) boom\n")
        log.write("Stack trace (most recent call first):\n#0  0x0000 in Star::Mock::boom() at StarMock.cpp:42\n")
        log.close()
        sys.stdout.flush()
        os.kill(os.getpid(), signal.SIGSEGV)
    checks = [{"name": "started", "ok": True, "msg": "", "tick": 1}]
    if status == "fail":
        checks.append({"name": "damage_applied", "ok": False, "msg": "expected 40 +- 0.01, got 50", "tick": 35})
    metrics = {}
    for k, v in d.items():
        if k.startswith("metric:"):
            metrics[k[7:]] = float(v)
    seed = int(arg("--seed", "0"))
    params = {}
    a = sys.argv
    for i, x in enumerate(a):
        if x == "--param":
            k, _, v = a[i + 1].partition("=")
            params[k] = v
    res = {"scenario": scenario, "id": scenario[len("/sbtest/scenarios/"):-4], "host": "sim",
           "status": "pass" if status == "crashafter" else status, "seed": seed, "ticks": 100,
           "wallSeconds": 0.1, "checks": checks, "metrics": metrics, "artifacts": [],
           "log": ["params=%s" % json.dumps(params, sort_keys=True)],
           "error": "boom" if status == "error" else None,
           "engineLog": {"errors": 0, "warnings": 0, "path": "starbound.log"}}
    json.dump(res, open(os.path.join(out_dir, "result.json"), "w"))
    if status == "crashafter":
        os.abort()
    sys.exit({"pass": 0, "skip": 0, "fail": 1, "error": 2, "timeout": 2}.get(status, 0))


if __name__ == "__main__":
    main()
