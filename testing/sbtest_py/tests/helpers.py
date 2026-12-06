"""Fake tree builder for self-tests: a repo with testing/ assets/scenarios and a dist/ of mocks."""
import os
import shutil
import stat
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))
MOCKS = os.path.join(HERE, "mocks")
TESTING = os.path.dirname(os.path.dirname(HERE))


class FakeTree:
    def __init__(self, tool=True, client=True, gtest=True):
        self.root = tempfile.mkdtemp(prefix="sbtest-selftest-")
        self.repo = os.path.join(self.root, "tree")
        self.dist = os.path.join(self.repo, "dist")
        self.out = os.path.join(self.root, "out")
        os.makedirs(self.dist)
        os.makedirs(os.path.join(self.repo, "assets", "opensb"))
        t = os.path.join(self.repo, "testing")
        os.makedirs(os.path.join(t, "assets", "sbtest", "scenarios"))
        os.makedirs(os.path.join(t, "baselines", "perf"))
        with open(os.path.join(t, "assets", "_metadata"), "w") as f:
            f.write('{"name": "sbtest"}')
        for name in ("impact.json", "visual.json"):
            shutil.copy(os.path.join(TESTING, name), os.path.join(t, name))
        # mocks are tiny: a small footprint keeps the RAM gate from serialising the self-tests
        with open(os.path.join(t, "profiles.json"), "w") as f:
            f.write('{"vanilla": {"assetDirectories": [], "memoryMB": 20, "startupSeconds": 5},'
                    ' "fu": {"assetDirectories": ["{workspace}/Mods/"], "memoryMB": 20}}')
        with open(os.path.join(t, "baselines", "unit_known.json"), "w") as f:
            f.write("{}")
        if tool:
            self._exe("mock_tool.py", "sbtest_tool")
        shutil.copy(os.path.join(MOCKS, "mock_tool.py"), os.path.join(self.dist, "mock_tool.py"))
        if client:
            self._exe("mock_client.py", "starbound")
        if gtest:
            self._exe("mock_gtest.py", "core_tests")
            self._exe("mock_gtest.py", "game_tests")

    def _exe(self, src, name):
        p = os.path.join(self.dist, name)
        with open(os.path.join(MOCKS, src)) as f:
            body = f.read()
        with open(p, "w") as f:
            f.write("#!%s\n" % sys.executable + body.split("\n", 1)[1])
        os.chmod(p, os.stat(p).st_mode | stat.S_IEXEC)

    def scenario(self, sid, tier=None, tags="", mock="", extra_header="", body=None):
        tier = tier or sid.split("/")[0]
        p = os.path.join(self.repo, "testing", "assets", "sbtest", "scenarios", sid + ".lua")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write("--! tier: %s\n--! tags: %s\n--! description: test %s\n%s" % (tier, tags, sid, extra_header))
            if mock:
                f.write("--@mock: %s\n" % mock)
            f.write(body or "scenario = {}\nfunction scenario.run(t) end\n")
        return p

    def write(self, rel, text):
        p = os.path.join(self.repo, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write(text)
        return p

    def args(self, command="sim", **kw):
        d = dict(command=command, profile=None, dist=self.dist, repo=self.repo, jobs=None, filter=None, tags=None,
                 seed=None, param=None, keep=False, json=False, timeout_scale=None, fail_fast=False)
        d.update(kw)
        return types.SimpleNamespace(**d)

    def ctx(self, command="sim", **kw):
        os.environ["SBTEST_OUT"] = self.out
        os.environ["SBTEST_MEM_RESERVE_MB"] = "0"
        from sbtest_py import context
        c = context.Context(self.args(command, **kw))
        c.new_run(command)
        return c

    def cleanup(self):
        os.environ.pop("SBTEST_MEM_RESERVE_MB", None)
        shutil.rmtree(self.root, ignore_errors=True)
