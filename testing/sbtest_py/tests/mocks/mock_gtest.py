#!/usr/bin/env python3
"""Mock gtest binary. MOCK_GTEST='Suite.A=pass,Suite.B=fail,Suite.C=hang,Suite.D=crash'.
Honours --gtest_filter (positive:...-negative:...) with * and ? globs."""
import fnmatch
import os
import signal
import sys
import time


def main():
    tests = [t.split("=") for t in os.environ.get("MOCK_GTEST", "A.pass=pass").split(",")]
    filt = "*"
    for a in sys.argv:
        if a.startswith("--gtest_filter="):
            filt = a.split("=", 1)[1]
    pos, _, neg = filt.partition("-")
    pos = pos.split(":") if pos else ["*"]
    neg = neg.split(":") if neg else []
    sel = [(n, s) for n, s in tests if any(fnmatch.fnmatchcase(n, p) for p in pos)
           and not any(fnmatch.fnmatchcase(n, p) for p in neg if p)]
    print("[==========] Running %d tests from 1 test suite." % len(sel), flush=True)
    failed = []
    for n, s in sel:
        print("[ RUN      ] %s" % n, flush=True)
        if s == "hang":
            time.sleep(3600)
        if s == "crash":
            print("Stack trace (most recent call first):\n#0  0x1 in Star::boom() at StarBoom.cpp:1", flush=True)
            os.kill(os.getpid(), signal.SIGSEGV)
        if s == "fail":
            print("/src/test/x_test.cpp:12: Failure\nValue of: x\n  Actual: false\nExpected: true", flush=True)
            print("[  FAILED  ] %s (3 ms)" % n, flush=True)
            failed.append(n)
        else:
            print("[       OK ] %s (1 ms)" % n, flush=True)
    print("[==========] %d tests ran." % len(sel))
    print("[  PASSED  ] %d tests." % (len(sel) - len(failed)))
    for n in failed:
        print("[  FAILED  ] %s" % n)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
