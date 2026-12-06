"""Scenario discovery from `--!` headers (DESIGN.md section 2) without loading the game."""
import os
import re

from . import util

PREFIX = "/sbtest/scenarios/"
HEADER_RX = re.compile(r"^--!\s*([A-Za-z_][\w-]*)\s*:\s*(.*)$")
TRUE = {"true", "yes", "1", "on"}
# tags that keep a scenario out of the normal sim/client tiers (they have their own tiers)
SPECIAL_TAGS = {"perf", "soak", "multiplayer", "tool"}


class Scenario:
    def __init__(self, path, asset_path, header, problems):
        self.path = path                      # file on disk
        self.asset_path = asset_path          # /sbtest/scenarios/sim/x/y.lua
        self.id = asset_path[len(PREFIX):-4] if asset_path.startswith(PREFIX) else asset_path
        self.header = header
        self.problems = problems
        self.tier = header.get("tier", "").strip().lower()
        self.tags = [t.strip().lower() for t in header.get("tags", "").split(",") if t.strip()]
        self.description = header.get("description", "")
        self.timeout = _int(header.get("timeout"), 3600)
        self.player = header.get("player", "").strip().lower() in TRUE
        self.slow = header.get("slow", "").strip().lower() in TRUE
        prof = header.get("profiles", "").strip()
        self.profiles = [p.strip() for p in prof.split(",") if p.strip()] if prof else None
        # runner-only extensions (not in DESIGN.md, optional):
        #   --! wallTimeout: <seconds>   override the wall-clock limit
        #   --! clients: <n>             mp tier: number of clients
        self.wall_timeout = _float(header.get("walltimeout"), None)
        self.clients = _int(header.get("clients"), 1)
        if self.id.startswith("client/tools/") and "tool" not in self.tags:
            self.tags.append("tool")

    @property
    def domain(self):
        parts = self.id.split("/")
        return parts[1] if len(parts) > 2 else ""

    def valid_for(self, profile):
        return self.profiles is None or profile in self.profiles

    def to_json(self):
        return {"id": self.id, "scenario": self.asset_path, "tier": self.tier, "tags": self.tags,
                "description": self.description, "timeout": self.timeout, "player": self.player,
                "slow": self.slow, "profiles": self.profiles, "file": self.path,
                "problems": self.problems}


def _int(v, d):
    try:
        return int(str(v).strip())
    except (TypeError, ValueError):
        return d


def _float(v, d):
    try:
        return float(str(v).strip())
    except (TypeError, ValueError):
        return d


def parse_header(text):
    header, problems = {}, []
    for line in text.splitlines():
        s = line.strip()
        if not s:
            continue
        if s.startswith("--!"):
            m = HEADER_RX.match(s)
            if not m:
                problems.append("malformed header line: %s" % s)
                continue
            key, val = m.group(1).lower(), m.group(2)
            # strip trailing "-- comment" (DESIGN.md examples annotate header lines that way)
            val = re.split(r"\s+--\s", " " + val, maxsplit=1)[0].strip()
            header[key] = val
        elif s.startswith("--"):
            continue
        else:
            break
    if "tier" not in header:
        problems.append("missing required header '--! tier:'")
    elif header["tier"].strip().lower() not in ("sim", "client"):
        problems.append("tier must be sim or client, got '%s'" % header["tier"])
    if "tags" not in header:
        problems.append("missing required header '--! tags:'")
    return header, problems


def scenario_root(ctx):
    return os.path.join(ctx.repo, "testing", "assets", "sbtest", "scenarios")


def discover(ctx):
    root = scenario_root(ctx)
    found = []
    if not os.path.isdir(root):
        return found
    for dp, dn, fn in os.walk(root):
        dn.sort()
        for f in sorted(fn):
            if not f.endswith(".lua"):
                continue
            p = os.path.join(dp, f)
            rel = os.path.relpath(p, os.path.join(ctx.repo, "testing", "assets")).replace(os.sep, "/")
            try:
                with open(p, "r", encoding="utf-8", errors="replace") as fh:
                    text = fh.read(8192)
            except OSError:
                continue
            header, problems = parse_header(text)
            sc = Scenario(p, "/" + rel, header, problems)
            top = sc.id.split("/")[0]
            if top in ("sim", "client") and sc.tier and sc.tier != top:
                problems.append("tier '%s' does not match folder '%s/'" % (sc.tier, top))
            found.append(sc)
    return found


def select(scenarios, ctx, tier=None, tags=None, filters=None, include_special=(), exclude_slow=False,
           explicit_ok=True):
    """Filter scenarios. tags: list; 'x' any-of, '!x' exclude, '+x' required.

    Scenarios tagged perf/soak/multiplayer/tool only appear when that tag is asked for
    (in tags or include_special) or the scenario is selected explicitly by id filter."""
    tags = [t.strip().lower() for t in (tags or []) if t.strip()]
    want = [t for t in tags if not t.startswith(("!", "+"))]
    req = [t[1:] for t in tags if t.startswith("+")]
    excl = [t[1:] for t in tags if t.startswith("!")]
    filters = filters or []
    out = []
    for sc in scenarios:
        if sc.problems and not sc.tier:
            continue
        if tier and sc.tier != tier:
            continue
        if not sc.valid_for(ctx.profile_name):
            continue
        by_id = bool(filters) and any(util.id_matches(sc.id, f) for f in filters)
        if filters and not by_id:
            continue
        if want and "*" not in want and not any(t in sc.tags for t in want):
            continue
        if any(t not in sc.tags for t in req):
            continue
        if any(t in sc.tags for t in excl):
            continue
        special = SPECIAL_TAGS.intersection(sc.tags)
        if special:
            asked = set(want) | set(req) | set(include_special)
            exact = any(sc.id == f.strip("/") for f in filters)
            if not (special & asked) and not exact and not (by_id and explicit_ok and "tool" not in special):
                continue
        if exclude_slow and sc.slow:
            continue
        out.append(sc)
    return out
