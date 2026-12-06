"""Resolves where things are (tree, dist, workspace, profile) and creates run directories."""
import os
import shutil
import sys

from . import util

HERE = os.path.dirname(os.path.abspath(__file__))
TESTING_DIR = os.path.dirname(HERE)
DEFAULT_REPO = os.path.dirname(TESTING_DIR)


class SetupError(Exception):
    pass


class Context:
    """Everything a tier needs to know about the environment of this invocation."""

    def __init__(self, args):
        self.args = args
        dist = getattr(args, "dist", None) or os.environ.get("SBTEST_DIST")
        repo = getattr(args, "repo", None) or os.environ.get("SBTEST_REPO")
        if dist and not repo:
            # --dist <tree>/dist: test that tree's assets/scenarios too (worktrees!)
            repo = os.path.dirname(os.path.abspath(dist.rstrip("/")))
        self.repo = os.path.abspath(repo or DEFAULT_REPO)
        self.dist = os.path.abspath(dist or os.path.join(self.repo, "dist"))
        self.testing = os.path.join(self.repo, "testing")
        if not os.path.isdir(self.testing):
            self.testing = TESTING_DIR
        ws = os.environ.get("SBTEST_WORKSPACE")
        if not ws:
            ws = os.path.dirname(self.repo)
        self.workspace = os.path.abspath(ws)
        self.profile_name = getattr(args, "profile", None) or os.environ.get("SBTEST_PROFILE") or "vanilla"
        self.profiles = self._load_profiles()
        if self.profile_name not in self.profiles:
            raise SetupError("unknown profile '%s' (known: %s)" % (self.profile_name, ", ".join(sorted(self.profiles))))
        self.profile = self.profiles[self.profile_name]
        self.out_root = os.path.abspath(os.environ.get("SBTEST_OUT") or os.path.join(TESTING_DIR, "out"))
        self.run_dir = None
        self.run_id = None
        self.timeout_scale = float(getattr(args, "timeout_scale", None) or 1.0)
        self.keep = bool(getattr(args, "keep", False))
        self.fail_fast = bool(getattr(args, "fail_fast", False))

    # --- profiles / bootconfig ------------------------------------------------
    def _load_profiles(self):
        for p in (os.path.join(self.testing, "profiles.json"), os.path.join(TESTING_DIR, "profiles.json")):
            data = util.read_json(p)
            if data:
                return {k: v for k, v in data.items() if not k.startswith("_")}
        return {"vanilla": {"assetDirectories": [], "assetSources": [], "memoryMB": 1600}}

    def expand(self, s):
        return s.replace("{repo}", self.repo).replace("{workspace}", self.workspace)

    def profile_list(self, key, profile=None):
        prof = self.profiles.get(profile or self.profile_name, {})
        return [self.expand(x) for x in prof.get(key, [])]

    def bootconfig(self, out_dir, extra_default_config=None, profile=None):
        """Write <out_dir>/boot.config per DESIGN.md section 10; returns its path."""
        storage = os.path.join(out_dir, "storage") + "/"
        os.makedirs(storage, exist_ok=True)
        dirs = [os.path.join(self.repo, "assets") + "/"]
        dirs += [d if d.endswith("/") else d + "/" for d in self.profile_list("assetDirectories", profile)]
        sources = [os.path.join(self.repo, "testing", "assets")] + self.profile_list("assetSources", profile)
        cfg = {"allowAdminCommandsFromAnyone": True, "anonymousConnectionsAreAdmin": True}
        cfg.update(extra_default_config or {})
        boot = {
            "assetDirectories": dirs,
            "assetSources": sources,
            "storageDirectory": storage,
            "logDirectory": os.path.join(out_dir, "") ,
            "assetsSettings": {"pathIgnore": [], "digestIgnore": [".*"]},
            "defaultConfiguration": cfg,
        }
        path = os.path.join(out_dir, "boot.config")
        util.write_json(path, boot)
        return path

    def memory_per_process_mb(self, host="sim"):
        stats = util.read_json(os.path.join(self.out_root, ".memstats.json"), {}) or {}
        measured = stats.get("%s:%s" % (self.profile_name, host))
        base = float(self.profile.get("memoryMB", 1600))
        if host == "client":
            base *= 1.5
        return max(base, float(measured or 0) * 1.1)

    def startup_seconds(self):
        return float(self.profile.get("startupSeconds", 15))

    def record_memory(self, host, peak_mb):
        if not peak_mb:
            return
        path = os.path.join(self.out_root, ".memstats.json")
        stats = util.read_json(path, {}) or {}
        key = "%s:%s" % (self.profile_name, host)
        old = stats.get(key)
        stats[key] = round(peak_mb if old is None else max(peak_mb, 0.7 * old + 0.3 * peak_mb), 1)
        try:
            util.write_json(path, stats)
        except OSError:
            pass

    def default_jobs(self, host="sim"):
        """Parallel engine processes: about cores/2, capped by RAM (each process holds the assets)."""
        req = getattr(self.args, "jobs", None)
        if req:
            return max(1, int(req)) if host != "client" else max(1, min(2, int(req)))
        if host == "client":
            return 1
        cores = os.cpu_count() or 2
        total = util.meminfo().get("MemTotal", 8192)
        per = self.memory_per_process_mb(host)
        by_mem = int((total * 0.6) // per)
        return max(1, min(cores // 2, by_mem))

    # --- binaries ---------------------------------------------------------------
    def binary(self, name):
        p = os.path.join(self.dist, name)
        return p if os.path.isfile(p) and os.access(p, os.X_OK) else None

    def require_binary(self, name):
        p = self.binary(name)
        if not p:
            raise SetupError("missing binary %s" % os.path.join(self.dist, name))
        return p

    # --- run directories --------------------------------------------------------
    def new_run(self, command):
        os.makedirs(self.out_root, exist_ok=True)
        base = "%s-%s" % (util.now_id(), command)
        rid, n = base, 1
        while os.path.exists(os.path.join(self.out_root, rid)):
            n += 1
            rid = "%s-%d" % (base, n)
        self.run_id = rid
        self.run_dir = os.path.join(self.out_root, rid)
        os.makedirs(self.run_dir)
        latest = os.path.join(self.out_root, "latest")
        try:
            if os.path.islink(latest) or os.path.exists(latest):
                os.unlink(latest)
            os.symlink(rid, latest)
        except OSError:
            pass
        return self.run_dir

    def case_dir(self, tier, cid):
        d = os.path.join(self.run_dir, tier, util.safe_name(cid))
        os.makedirs(d, exist_ok=True)
        return d

    def cleanup_case(self, out_dir, failed):
        """Drop bulky per-case storage of passing cases unless --keep."""
        if self.keep or failed:
            return
        st = os.path.join(out_dir, "storage")
        if os.path.isdir(st) and out_dir.startswith(self.out_root):
            shutil.rmtree(st, ignore_errors=True)

    def dist_flag(self):
        """Flags that reproduce this tree/profile selection in a re-run command."""
        parts = []
        if os.path.abspath(self.repo) != os.path.abspath(DEFAULT_REPO) or self.dist != os.path.join(self.repo, "dist"):
            parts += ["--dist", self.dist]
        if self.profile_name != "vanilla":
            parts += ["--profile", self.profile_name]
        return parts

    def sbtest_cmd(self):
        rel = os.path.relpath(os.path.join(TESTING_DIR, "sbtest"), os.getcwd())
        return rel if not rel.startswith("../..") else os.path.join(TESTING_DIR, "sbtest")
