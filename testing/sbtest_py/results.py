"""Result model shared by every tier.

A run is a list of TierResults; each holds CaseResults. Case status values extend the
scenario statuses of DESIGN.md section 7:
  pass fail error timeout skip crash   (scenario statuses)
  known      a failure listed in a baseline/known file (does not fail the run)
  new        no baseline to compare against (does not fail the run)
  missing    could not run: binary or input missing (makes the run INCOMPLETE)
"""
import time

FAILING = {"fail", "error", "timeout", "crash"}
OK = {"pass", "skip", "known", "new"}


class CaseResult:
    def __init__(self, tier, cid, status="pass", **kw):
        self.tier = tier
        self.id = cid
        self.status = status
        self.wallSeconds = kw.pop("wallSeconds", None)
        self.checks = kw.pop("checks", [])
        self.metrics = kw.pop("metrics", {})
        self.artifacts = kw.pop("artifacts", [])
        self.error = kw.pop("error", None)
        self.outDir = kw.pop("outDir", None)
        self.rerun = kw.pop("rerun", None)
        self.notes = kw.pop("notes", [])
        self.extra = kw  # anything else: ticks, seed, engineLog, logTail, stackTrace, ...

    @property
    def failed(self):
        return self.status in FAILING

    def failed_checks(self):
        return [c for c in self.checks if not c.get("ok", True)]

    def to_json(self):
        d = {
            "tier": self.tier, "id": self.id, "status": self.status,
            "wallSeconds": self.wallSeconds, "checks": self.checks, "metrics": self.metrics,
            "artifacts": self.artifacts, "error": self.error, "outDir": self.outDir,
            "rerun": self.rerun, "notes": self.notes,
        }
        d.update(self.extra)
        return d

    @classmethod
    def from_json(cls, d):
        d = dict(d)
        return cls(d.pop("tier"), d.pop("id"), d.pop("status"), **d)


class TierResult:
    def __init__(self, name, title=None):
        self.name = name
        self.title = title or name
        self.cases = []
        self.notes = []
        self.status = None  # computed unless forced (e.g. "missing")
        self.started = time.time()
        self.seconds = None

    def add(self, case):
        self.cases.append(case)
        return case

    def finish(self):
        self.seconds = time.time() - self.started
        if self.status is None:
            self.status = compute_status([c.status for c in self.cases])
        return self

    def counts(self):
        out = {}
        for c in self.cases:
            out[c.status] = out.get(c.status, 0) + 1
        return out

    def to_json(self):
        return {"tier": self.name, "title": self.title, "status": self.status,
                "seconds": self.seconds, "counts": self.counts(), "notes": self.notes,
                "cases": [c.to_json() for c in self.cases]}

    @classmethod
    def from_json(cls, d):
        t = cls(d["tier"], d.get("title"))
        t.status = d.get("status")
        t.seconds = d.get("seconds")
        t.notes = d.get("notes", [])
        t.cases = [CaseResult.from_json(c) for c in d.get("cases", [])]
        return t


def compute_status(statuses):
    statuses = list(statuses)
    if any(s in FAILING for s in statuses):
        return "fail"
    if any(s == "missing" for s in statuses):
        return "missing"
    if not statuses:
        return "empty"
    return "pass"


def run_verdict(tiers):
    """-> (word, exit_code). PASS 0, FAIL 1, INCOMPLETE 2 (a tier could not run)."""
    sts = [t.status for t in tiers]
    if any(s in ("fail",) for s in sts):
        return "FAIL", 1
    if any(s in ("missing", "error") for s in sts):
        return "INCOMPLETE", 2
    if not sts or all(s == "empty" for s in sts):
        # A filter that matches nothing must not look like a green run.
        return "NOTHING RAN", 2
    return "PASS", 0
