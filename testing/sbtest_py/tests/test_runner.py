import io
import json
import os
import time
import unittest
from contextlib import redirect_stdout, redirect_stderr

import numpy as np
from PIL import Image

from sbtest_py import cli, impact, imagediff, runner, scenario_tiers, scenarios, unit_tier, util, assets_tier
from sbtest_py.tests.helpers import FakeTree


def quiet(fn, *a, **kw):
    with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
        return fn(*a, **kw)


class SimRunnerTest(unittest.TestCase):
    def setUp(self):
        self.ft = FakeTree()

    def tearDown(self):
        self.ft.cleanup()

    def run_one(self, mock, header="", **ctxkw):
        self.ft.scenario("sim/x/case", tags="smoke", mock=mock, extra_header=header)
        ctx = self.ft.ctx(**ctxkw)
        sc = [s for s in scenarios.discover(ctx) if s.id == "sim/x/case"][0]
        return runner.run_sim(ctx, sc), ctx

    def test_pass_and_bootconfig(self):
        c, ctx = self.run_one("status=pass metric:frame_ms=3", param=["level=3", 'cfg={"a":1}', "name=bob"])
        self.assertEqual(c.status, "pass")
        self.assertEqual(c.metrics, {"frame_ms": 3.0})
        self.assertEqual(c.extra["seed"], 1234)
        self.assertIn('"cfg": "{\\"a\\": 1}"', c.extra["log"][0])  # JSON params re-serialised for the tool
        self.assertIn("--seed 1234", c.rerun)
        boot = util.read_json(os.path.join(c.outDir, "boot.config"))
        self.assertEqual(boot["assetDirectories"], [os.path.join(self.ft.repo, "assets") + "/"])
        self.assertEqual(boot["assetSources"], [os.path.join(self.ft.repo, "testing", "assets")])
        self.assertTrue(boot["storageDirectory"].startswith(c.outDir))
        self.assertEqual(boot["logDirectory"].rstrip("/"), c.outDir)
        self.assertEqual(boot["assetsSettings"]["digestIgnore"], [".*"])
        self.assertFalse(os.path.exists(os.path.join(c.outDir, "storage")))  # cleaned (passing, no --keep)

    def test_fail(self):
        c, _ = self.run_one("status=fail logerror=oops")
        self.assertEqual(c.status, "fail")
        self.assertEqual([x["name"] for x in c.failed_checks()], ["damage_applied"])
        self.assertEqual(c.extra["engineLog"]["errors"], 1)
        self.assertIn("oops", c.extra["engineLog"]["errorExcerpts"][0])
        self.assertTrue(os.path.exists(os.path.join(c.outDir, "storage")))  # kept for failures

    def test_crash(self):
        c, _ = self.run_one("status=crash")
        self.assertEqual(c.status, "crash")
        self.assertIn("SIGSEGV", c.error)
        self.assertTrue(any("StarMock.cpp:42" in l for l in c.extra["stackTrace"]))
        self.assertTrue(any("Fatal Exception" in l for l in c.extra["logTail"]))
        self.assertEqual([x["name"] for x in c.checks], ["started"])  # recovered from events.jsonl

    def test_crash_after_result(self):
        c, _ = self.run_one("status=crashafter")
        self.assertEqual(c.status, "crash")
        self.assertIn("after writing result", c.notes[0])

    def test_timeout_kills_group(self):
        t0 = time.time()
        c, _ = self.run_one("status=hang", header="--! wallTimeout: 1.5\n")
        self.assertLess(time.time() - t0, 10)
        self.assertEqual(c.status, "timeout")
        self.assertIn("wall-clock", c.error)

    def test_host_timeout_and_error_and_setup(self):
        for mock, st in (("status=timeout", "timeout"), ("status=error", "error"), ("status=setup", "error"),
                         ("status=skip", "skip")):
            c, _ = self.run_one(mock)
            self.assertEqual(c.status, st, mock)

    def test_missing_tool(self):
        os.unlink(os.path.join(self.ft.dist, "sbtest_tool"))
        c, _ = self.run_one("status=pass")
        self.assertEqual(c.status, "missing")


class ParallelTest(unittest.TestCase):
    def test_parallel_jobs(self):
        ft = FakeTree()
        try:
            for i in range(6):
                ft.scenario("sim/p/s%d" % i, tags="smoke", mock="status=pass sleep=1")
            ctx = ft.ctx(jobs=3)
            t0 = time.time()
            tier = quiet(scenario_tiers.run_sim_tier, ctx)
            dt = time.time() - t0
            self.assertEqual(tier.status, "pass")
            self.assertEqual(len(tier.cases), 6)
            self.assertLess(dt, 5.5)  # 2 waves of ~1.2 s, not 6 serial seconds
            self.assertTrue(any("max parallel processes: 3" in n for n in tier.notes), tier.notes)
            dirs = {c.outDir for c in tier.cases}
            self.assertEqual(len(dirs), 6)  # isolated outDirs
        finally:
            ft.cleanup()

    def test_fail_fast(self):
        ft = FakeTree()
        try:
            ft.scenario("sim/p/a0", tags="smoke", mock="status=fail")
            for i in range(1, 4):
                ft.scenario("sim/p/a%d" % i, tags="smoke", mock="status=pass sleep=0.3")
            ctx = ft.ctx(jobs=1, fail_fast=True)
            tier = quiet(scenario_tiers.run_sim_tier, ctx)
            st = [c.status for c in tier.cases]
            self.assertEqual(st[0], "fail")
            self.assertIn("skip", st)
        finally:
            ft.cleanup()

    def test_memory_gate(self):
        ft = FakeTree()
        try:
            ctx = ft.ctx(jobs=4)
            sched = runner.Scheduler(ctx, 4, mem_per_job_mb=10 ** 7)  # impossible footprint
            res = sched.run(list(range(3)), lambda i: (time.sleep(0.2), runner.CaseResult("x", str(i), "pass"))[1])
            self.assertEqual(sched.max_parallel, 1)  # gate forces serial, but still progresses
            self.assertEqual([r.status for r in res], ["pass"] * 3)
        finally:
            ft.cleanup()


def _png(path, color=(40, 80, 160), size=(320, 180), square=None, noise=0):
    a = np.zeros((size[1], size[0], 4), dtype=np.uint8)
    a[...] = color + (255,)
    if square:
        x, y, w, h = square
        a[y:y + h, x:x + w] = (250, 250, 30, 255)
    rng = np.random.default_rng(1)
    for _ in range(noise):
        a[rng.integers(size[1]), rng.integers(size[0])] = (255, 255, 255, 255)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(a).save(path)
    return path


class ImageDiffTest(unittest.TestCase):
    def setUp(self):
        self.ft = FakeTree()
        self.d = self.ft.root

    def tearDown(self):
        self.ft.cleanup()

    def cmp(self, **kw):
        b = _png(os.path.join(self.d, "b.png"))
        c = _png(os.path.join(self.d, "c.png"), **kw)
        return imagediff.compare(b, c, imagediff.thresholds({}, "x", "y"), out_prefix=os.path.join(self.d, "o"))

    def test_identical(self):
        r = self.cmp()
        self.assertTrue(r["ok"])
        self.assertEqual(r["changedPercent"], 0)

    def test_single_pixel_noise_ignored(self):
        r = self.cmp(noise=40)
        self.assertTrue(r["ok"], r)
        self.assertGreater(r["changedPercent"], 0)
        self.assertTrue(os.path.exists(r["images"]["heatmap"]))

    def test_real_change_detected(self):
        r = self.cmp(square=(100, 50, 30, 30))
        self.assertFalse(r["ok"])
        self.assertEqual(r["changedBox"], [100, 50, 30, 30])
        self.assertTrue(os.path.exists(r["images"]["sideBySide"]))
        with Image.open(r["images"]["sideBySide"]) as im:
            self.assertEqual(im.size, (320 * 3 + 12, 180))

    def test_ignore_region_and_override(self):
        b = _png(os.path.join(self.d, "b.png"))
        c = _png(os.path.join(self.d, "c.png"), square=(100, 50, 30, 30))
        cfg = {"default": {"channelTolerance": 24}, "scenarios": {"client/a:main": {"ignoreRegions": [[90, 40, 50, 50]]}}}
        self.assertTrue(imagediff.compare(b, c, imagediff.thresholds(cfg, "client/a", "main"))["ok"])
        self.assertFalse(imagediff.compare(b, c, imagediff.thresholds(cfg, "client/a", "other"))["ok"])

    def test_size_mismatch(self):
        r = self.cmp(size=(160, 90))
        self.assertFalse(r["ok"])
        self.assertIn("size differs", r["reason"])


class ClientTierTest(unittest.TestCase):
    def test_visual_new_pass_fail(self):
        ft = FakeTree()
        try:
            ft.scenario("client/ui/same", tags="ui", mock="shot=main noise=30")
            ft.scenario("client/ui/changed", tags="ui", mock="shot=main square=10,10,60,60")
            ft.scenario("client/ui/fresh", tags="ui", mock="shot=main")
            ft.scenario("client/ui/boom", tags="ui", mock="status=crash")
            for sid in ("client/ui/same", "client/ui/changed"):
                _png(os.path.join(ft.repo, "testing", "baselines", "screenshots", sid, "main.png"), size=(1280, 720))
            ctx = ft.ctx("client")
            tier = quiet(scenario_tiers.run_client_tier, ctx)
            st = {c.id: c for c in tier.cases}
            self.assertEqual(st["client/ui/same"].status, "pass")
            self.assertEqual(st["client/ui/changed"].status, "fail")
            self.assertEqual(st["client/ui/changed"].failed_checks()[0]["name"], "visual:main")
            self.assertTrue(os.path.exists(st["client/ui/changed"].extra["visual"][0]["images"]["heatmap"]))
            self.assertEqual(st["client/ui/fresh"].status, "pass")
            self.assertEqual(st["client/ui/fresh"].extra["visual"][0]["status"], "new")
            self.assertEqual(st["client/ui/boom"].status, "crash")
            cfg = util.read_json(os.path.join(st["client/ui/same"].outDir, "client_config.json"))
            self.assertEqual(cfg["scenario"], "/sbtest/scenarios/client/ui/same.lua")
            self.assertEqual(cfg["windowSize"], [1280, 720])
            cmd = util.read_json(os.path.join(st["client/ui/same"].outDir, "cmd.json"))
            self.assertEqual(cmd["env"]["SDL_VIDEODRIVER"], "offscreen")
        finally:
            ft.cleanup()


class UnitTierTest(unittest.TestCase):
    def test_gtest_fail_hang_crash_known_skip(self):
        ft = FakeTree()
        try:
            os.environ["MOCK_GTEST"] = ("A.ok=pass,A.bad=fail,A.known=fail,B.hang=hang,B.after=pass,"
                                        "C.crash=crash,C.last=pass,S.skipme=hang")
            with open(os.path.join(ft.repo, "testing", "baselines", "unit_known.json"), "w") as f:
                json.dump({"skip": {"game_tests": [{"test": "S.*", "reason": "hangs"}]},
                           "knownFail": {"game_tests": [{"test": "A.known", "reason": "upstream"}]}}, f)
            ctx = ft.ctx("unit")
            tier = unit_tier.run(ctx, ["game_tests"], per_test=1.5)
            st = {c.id: c for c in tier.cases}
            self.assertEqual(st["game_tests/A.bad"].status, "fail")
            self.assertIn("Failure", st["game_tests/A.bad"].error)
            self.assertEqual(st["game_tests/A.known"].status, "known")
            self.assertEqual(st["game_tests/B.hang"].status, "timeout")
            self.assertEqual(st["game_tests/C.crash"].status, "crash")
            self.assertTrue(st["game_tests/C.crash"].extra["stackTrace"])
            summ = st["game_tests (summary)"]
            self.assertEqual(summ.metrics["tests"], 7)       # resumed after hang and crash
            self.assertEqual(summ.metrics["pass"], 3)        # A.ok, B.after, C.last
            self.assertTrue(any("S.*" in n for n in summ.notes))
            self.assertNotIn("game_tests/S.skipme", st)
            self.assertEqual(tier.status, "fail")
            boot = util.read_json(os.path.join(summ.outDir, "boot.config"))
            self.assertIn("assetDirectories", boot)
        finally:
            os.environ.pop("MOCK_GTEST", None)
            ft.cleanup()


class AssetsTierTest(unittest.TestCase):
    def test_only_new_failures_fail(self):
        ft = FakeTree()
        try:
            rep = os.path.join(ft.root, "va.json")
            with open(rep, "w") as f:
                json.dump({"failures": [{"kind": "monsters", "name": "old", "error": "x"},
                                        {"kind": "items", "name": "new1", "error": "boom"}], "checked": 100}, f)
            os.environ["MOCK_VALIDATE_ASSETS"] = rep
            with open(os.path.join(ft.repo, "testing", "baselines", "assets_known.json"), "w") as f:
                json.dump({"vanilla": ["monsters:old", "items:gone"]}, f)
            ctx = ft.ctx("assets")
            tier = assets_tier.run(ctx)
            c = tier.cases[0]
            self.assertEqual(c.status, "fail")
            self.assertEqual([x["name"] for x in c.failed_checks()], ["asset:items:new1"])
            self.assertEqual(c.metrics["known"], 1)
            self.assertTrue(any("items:gone" in n for n in c.notes))
            with open(os.path.join(ft.repo, "testing", "baselines", "assets_known.json"), "w") as f:
                json.dump({"vanilla": ["monsters:old", "items:new1"]}, f)
            self.assertEqual(assets_tier.run(ft.ctx("assets")).status, "pass")
        finally:
            os.environ.pop("MOCK_VALIDATE_ASSETS", None)
            ft.cleanup()


class ImpactTest(unittest.TestCase):
    def setUp(self):
        self.ft = FakeTree()
        self.data = impact.load_rules(self.ft.ctx())

    def tearDown(self):
        self.ft.cleanup()

    def test_projectile(self):
        p = impact.plan(["source/game/StarProjectile.cpp"], self.data)
        self.assertIn("sim", p["tiers"])
        self.assertIn("unit", p["tiers"])
        self.assertTrue({"projectile", "combat"} <= set(p["tags"]["sim"]))
        self.assertIn("static", p["tiers"])

    def test_rendering_and_ui(self):
        p = impact.plan(["source/rendering/StarTilePainter.cpp"], self.data)
        self.assertEqual(p["tags"]["client"], ["*"])
        self.assertNotIn("sim", p["tiers"])
        p = impact.plan(["source/frontend/StarInventory.cpp"], self.data)
        self.assertIn("ui", p["tags"]["client"])

    def test_assets(self):
        p = impact.plan(["assets/opensb/monsters/foo/foo.monstertype"], self.data)
        self.assertIn("monster", p["tags"]["sim"])
        self.assertIn("assets", p["tiers"])
        p = impact.plan(["mods/overhaul/items/active/weapons/x.activeitem"], self.data)
        self.assertIn("combat", p["tags"]["sim"])

    def test_scenario_and_fallback_and_docs(self):
        p = impact.plan(["testing/assets/sbtest/scenarios/sim/combat/melee.lua"], self.data)
        self.assertEqual(p["scenarios"], ["sim/combat/melee"])
        self.assertIn("sim", p["tiers"])
        p = impact.plan(["weird/unknown.bin"], self.data)
        self.assertIn("[fallback]", p["files"][0]["rules"][0])
        self.assertEqual(p["tags"]["sim"], ["smoke"])
        p = impact.plan(["README.md"], self.data)
        self.assertEqual(list(p["tiers"]), ["static"])
        p = impact.plan(["testing/sbtest_py/runner.py"], self.data)
        self.assertIn("selftest", p["tiers"])

    def test_every_source_dir_is_mapped(self):
        src = os.path.join(os.path.dirname(util.__file__), "..", "..", "source")
        if not os.path.isdir(src):
            self.skipTest("no source tree")
        unmapped = []
        for d in sorted(os.listdir(src)):
            for dp, dn, fn in os.walk(os.path.join(src, d)):
                if "extern" in dp or "vcpkg" in dp:
                    break
                for f in fn:
                    if f.endswith(".cpp"):
                        rel = os.path.relpath(os.path.join(dp, f), os.path.join(src, "..")).replace(os.sep, "/")
                        p = impact.plan([rel], self.data)
                        if "[fallback]" in p["files"][0]["rules"][0]:
                            unmapped.append(rel)
                break
        self.assertEqual(unmapped, [])


class CliTest(unittest.TestCase):
    def setUp(self):
        self.ft = FakeTree()
        os.environ["SBTEST_OUT"] = self.ft.out
        os.environ["SBTEST_MEM_RESERVE_MB"] = "0"

    def tearDown(self):
        os.environ.pop("SBTEST_OUT", None)
        self.ft.cleanup()

    def main(self, *argv):
        so, se = io.StringIO(), io.StringIO()
        with redirect_stdout(so), redirect_stderr(se):
            code = cli.main(list(argv) + ["--dist", self.ft.dist])
        return code, so.getvalue(), se.getvalue()

    def test_sim_exit_codes_and_report(self):
        self.ft.scenario("sim/a/pass", tags="smoke", mock="status=pass")
        code, out, _ = self.main("sim")
        self.assertEqual(code, 0)
        self.assertIn("sbtest sim: PASS", out)
        self.ft.scenario("sim/a/fail", tags="smoke", mock="status=fail")
        code, out, _ = self.main("sim", "--seed", "77")
        self.assertEqual(code, 1)
        latest = os.path.join(self.ft.out, "latest")
        self.assertTrue(os.path.islink(latest))
        rep = util.read_json(os.path.join(latest, "report.json"))
        self.assertEqual(rep["verdict"], "FAIL")
        with open(os.path.join(latest, "summary.md")) as f:
            md = f.read()
        self.assertLess(md.index("## Failures"), md.index("## Results"))
        self.assertIn("`damage_applied` @tick 35", md)
        self.assertIn("sim --filter sim/a/fail --seed 77", md)
        code, out, _ = self.main("report")
        self.assertEqual(code, 1)

    def test_json_and_list(self):
        self.ft.scenario("sim/a/pass", tags="smoke,combat", mock="status=pass")
        code, out, err = self.main("sim", "--json", "--tags", "combat")
        self.assertEqual(json.loads(out)["verdict"], "PASS")
        code, out, _ = self.main("list", "--json")
        self.assertEqual(json.loads(out)[0]["id"], "sim/a/pass")

    def test_incomplete_when_tool_missing(self):
        self.ft.scenario("sim/a/pass", tags="smoke", mock="status=pass")
        os.unlink(os.path.join(self.ft.dist, "sbtest_tool"))
        code, out, _ = self.main("sim")
        self.assertEqual(code, 2)
        self.assertIn("INCOMPLETE", out)

    def test_quick(self):
        os.environ["MOCK_GTEST"] = "A.ok=pass"
        try:
            self.ft.scenario("sim/a/smoke", tags="smoke", mock="status=pass")
            self.ft.scenario("sim/a/slow", tags="smoke", mock="status=fail", extra_header="--! slow: true\n")
            self.ft.scenario("sim/a/other", tags="combat", mock="status=fail")
            code, out, _ = self.main("quick")
            self.assertEqual(code, 0, out)
            rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
            self.assertEqual([t["tier"] for t in rep["tiers"]], ["static", "unit", "assets", "sim"])
            self.assertEqual([c["id"] for c in rep["tiers"][3]["cases"]], ["sim/a/smoke"])
        finally:
            os.environ.pop("MOCK_GTEST", None)

    def test_perf_and_baseline(self):
        self.ft.scenario("sim/perf/p", tags="perf", mock="status=pass metric:tick_ms=5")
        code, out, _ = self.main("perf", "--repeat", "2")
        self.assertEqual(code, 0)
        rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
        self.assertEqual(rep["tiers"][0]["cases"][0]["status"], "new")
        code, out, _ = self.main("baseline", "--perf")
        self.assertIn("dry run", out)
        code, out, _ = self.main("baseline", "--perf", "--yes")
        base = util.read_json(os.path.join(self.ft.repo, "testing", "baselines", "perf", "vanilla.json"))
        self.assertEqual(base["scenarios"]["sim/perf/p"]["tick_ms"]["value"], 5.0)
        base["scenarios"]["sim/perf/p"]["tick_ms"]["value"] = 2.0
        util.write_json(os.path.join(self.ft.repo, "testing", "baselines", "perf", "vanilla.json"), base)
        code, out, _ = self.main("perf", "--repeat", "1")
        self.assertEqual(code, 1)
        self.assertIn("perf:tick_ms", out)

    def test_screenshot_baseline_flow(self):
        self.ft.scenario("client/ui/a", tags="ui", mock="shot=main")
        code, out, _ = self.main("client")
        self.assertEqual(code, 0)
        code, out, _ = self.main("baseline", "--screenshots", "--yes")
        dst = os.path.join(self.ft.repo, "testing", "baselines", "screenshots", "client", "ui", "a", "main.png")
        self.assertTrue(os.path.exists(dst))
        self.ft.scenario("client/ui/a", tags="ui", mock="shot=main square=0,0,200,200")
        code, out, _ = self.main("client")
        self.assertEqual(code, 1)

    def test_shot(self):
        self.ft.scenario("client/tools/shot", tags="tool", mock="")
        code, out, _ = self.main("shot", "--world", "planet:garden:7", "--pos", "10,20", "--zoom", "2",
                                 "--spawn", "monster:poptop@1,2", "--hide-ui", "--name", "look", "--size", "320x200")
        self.assertEqual(code, 0, out)
        png = [l for l in out.splitlines() if l.endswith(".png")]
        self.assertEqual(len(png), 1)
        self.assertTrue(os.path.exists(png[0]))
        with Image.open(png[0]) as im:
            self.assertEqual(im.size, (320, 200))
        rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
        c = rep["tiers"][0]["cases"][0]
        params = json.loads(c["log"][0][len("params="):])
        self.assertEqual(params["world"], {"type": "planet", "planetType": "garden", "seed": 7})
        self.assertEqual(params["position"], [10.0, 20.0])
        self.assertEqual(params["spawn"], [{"kind": "monster", "type": "poptop", "position": [1.0, 2.0]}])
        self.assertTrue(params["hideUI"])

    def test_mp(self):
        self.ft._exe("mock_server.py", "starbound_server")
        self.ft.scenario("client/multiplayer/two", tags="multiplayer", mock="shot=main",
                         extra_header="--! clients: 2\n")
        code, out, _ = self.main("mp")
        self.assertEqual(code, 0, out)
        rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
        c = rep["tiers"][0]["cases"][0]
        self.assertEqual(len(c["clients"]), 2)
        self.assertEqual({x["name"] for x in c["checks"]}, {"client0.rendered", "client1.rendered"})
        cfg = util.read_json(os.path.join(c["outDir"], "client1", "client_config.json"))
        self.assertEqual(cfg["clientIndex"], 1)
        self.assertIn("port", cfg["server"])

    def test_soak_smoke(self):
        self.ft.scenario("sim/soak/s", tags="soak", mock="status=pass sleep=1")
        code, out, _ = self.main("soak")
        self.assertEqual(code, 0, out)
        rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
        self.assertEqual(rep["timeoutScale"], 10.0)
        self.assertIn("rssSeries", rep["tiers"][0]["cases"][0])

    def test_changed_files(self):
        self.ft.scenario("sim/combat/x", tags="combat", mock="status=pass")
        self.ft.scenario("sim/movement/y", tags="movement", mock="status=fail")
        os.environ["MOCK_GTEST"] = "A.ok=pass"
        try:
            code, out, _ = self.main("changed", "--files", "source/game/StarProjectile.cpp")
        finally:
            os.environ.pop("MOCK_GTEST", None)
        self.assertEqual(code, 0, out)
        self.assertIn("projectile", out)
        rep = util.read_json(os.path.join(self.ft.out, "latest", "report.json"))
        sim = [t for t in rep["tiers"] if t["tier"] == "sim"][0]
        self.assertEqual([c["id"] for c in sim["cases"]], ["sim/combat/x"])
        code, out, _ = self.main("changed", "--dry-run", "--files", "source/rendering/StarWorldPainter.cpp")
        self.assertIn("client", out)


if __name__ == "__main__":
    unittest.main()
