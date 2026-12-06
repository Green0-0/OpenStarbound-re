import os
import unittest

from sbtest_py import sbjson, scenarios, static_tier, util, assetsdiff, perf
from sbtest_py.tests.helpers import FakeTree


class SbJsonTest(unittest.TestCase):
    def ok(self, text):
        return sbjson.parse(text)

    def bad(self, text, frag):
        with self.assertRaises(sbjson.JsonError) as cm:
            sbjson.parse(text)
        self.assertIn(frag, str(cm.exception))
        return cm.exception

    def test_engine_extensions(self):
        self.assertEqual(self.ok('// c\n{"a": /* x */ 1}'), {"a": 1})
        self.assertEqual(self.ok('﻿{"a": "line\nbreak"}'), {"a": "line\nbreak"})
        self.assertEqual(self.ok('[1., -0, 2e3, "\\ud83d\\ude00"]'), [1.0, 0, 2000.0, "\U0001F600"])

    def test_engine_rejections(self):
        self.bad('{"a": 1,}', "bad string")
        self.bad('[1,]', "trailing comma")
        e = self.bad('{\n "a": 1,\n "a": 2}', "duplicate entry for key 'a'")
        self.assertEqual(e.line, 3)
        self.bad('{} x', "extra data")
        self.bad('"str"', "top level")
        self.bad('[NaN]', "unexpected character")
        self.bad('[01]', "bad array")
        self.bad('[1e]', "bad double")
        self.bad('[9223372036854775808]', "int64")
        self.bad('{/* x', "no matching")
        self.bad('/ {}', "invalid comment")
        self.bad('{a: 1}', "bad string")

    def test_bytes(self):
        v, w = sbjson.parse_bytes(b'{"a": "\xff"}')
        self.assertEqual(v, {"a": "�"})
        self.assertTrue(any("UTF-8" in x for x in w))


class PatchTest(unittest.TestCase):
    def test_valid(self):
        e, w = static_tier.validate_patch([{"op": "add", "path": "/a/-", "value": 1},
                                           [{"op": "test", "path": "/b", "inverse": True}, {"op": "remove", "path": "/b"}],
                                           "/other.config", {"op": "copy", "from": "/x", "path": "/y"}])
        self.assertEqual(e, [])
        self.assertEqual(static_tier.validate_patch({"merge": "object"}), ([], []))

    def test_invalid(self):
        e, w = static_tier.validate_patch([{"op": "ad", "path": "/a"}, {"op": "add", "path": "a", "value": 1},
                                           {"op": "replace", "path": "/a"}, {"op": "move", "path": "/a"},
                                           {"path": "/x"}, 5, {"op": "add", "path": "/a~2", "value": 1}])
        text = "\n".join(e)
        for frag in ("invalid op 'ad'", "must start with '/'", "needs 'value'", "needs 'from'", "missing string 'op'",
                     "wrong type", "invalid '~' escape"):
            self.assertIn(frag, text)
        e, w = static_tier.validate_patch([{"op": "add", "path": "/a", "value": 1, "valeu": 2}])
        self.assertEqual(e, [])
        self.assertIn("unknown keys", w[0])

    def test_patchlist(self):
        e, _ = static_tier.validate_patchlist([{"paths": ["/a.config"], "patches": ["/p.patch", [{"op": "add"}]]}])
        self.assertTrue(any("has no 'path'" in x for x in e))

    def test_classify(self):
        self.assertEqual(static_tier.classify("x.monstertype"), "json")
        self.assertEqual(static_tier.classify("player.config.patch"), "patch")
        self.assertEqual(static_tier.classify("player.config.patch3"), "patch")
        self.assertEqual(static_tier.classify("a.patch.lua"), "lua")
        self.assertEqual(static_tier.classify("a.png"), None)
        self.assertEqual(static_tier.classify("a.weirdext"), "sniff")
        self.assertEqual(static_tier.patch_target("/player.config.patch"), "/player.config")


class StaticTierTest(unittest.TestCase):
    def test_static_on_fake_tree(self):
        ft = FakeTree()
        try:
            ft.write("assets/opensb/good.config", '// ok\n{"a": 1}')
            ft.write("assets/opensb/dup.object", '{"a": 1,\n "a": 2}')
            ft.write("assets/opensb/bad.config.patch", '[{"op": "add", "path": "/x"}]')
            ft.write("assets/opensb/bom.json", '﻿{"a": 1}')
            ft.write("assets/opensb/scripts/bad.lua", "function x( end")
            ft.scenario("sim/smoke/ok", tags="smoke")
            ft.write("testing/assets/sbtest/scenarios/sim/smoke/noheader.lua", "scenario = {}\n")
            os.unlink(os.path.join(ft.dist, "sbtest_tool"))  # force luac fallback
            ctx = ft.ctx("static")
            tier = static_tier.run(ctx)
            ids = {c.id: c for c in tier.cases}
            self.assertEqual(tier.status, "fail")
            self.assertIn("opensb:/dup.object", ids)
            self.assertIn("duplicate entry", ids["opensb:/dup.object"].error)
            self.assertIn("needs 'value'", ids["opensb:/bad.config.patch"].error)
            self.assertNotIn("opensb:/good.config", ids)
            lint = ids["json+patch lint"]
            self.assertTrue(any("BOM" in n for n in lint.notes))
            meta = ids["sbtest metadata (scenario headers, configs)"]
            self.assertEqual(meta.status, "fail")
            self.assertIn("missing required header", meta.error)
            lua = [c for c in tier.cases if c.id.startswith("lua")][0]
            if lua.status != "skip":  # luac5.4 available
                self.assertEqual(lua.status, "fail")
        finally:
            ft.cleanup()


class ScenarioHeaderTest(unittest.TestCase):
    def test_header(self):
        h, p = scenarios.parse_header("--! tier: sim        -- sim | client\n--! tags: combat, Monster\n"
                                      "--! timeout: 1800  -- ticks\n-- plain comment\n--! slow: true\nlocal x = 1\n--! tags: late")
        self.assertEqual(p, [])
        self.assertEqual(h["tier"], "sim")
        self.assertEqual(h["timeout"], "1800")
        self.assertEqual(h["tags"], "combat, Monster")
        self.assertEqual(h["slow"], "true")

    def test_select(self):
        ft = FakeTree()
        try:
            ft.scenario("sim/combat/a", tags="combat, smoke")
            ft.scenario("sim/combat/b", tags="combat", extra_header="--! slow: true\n")
            ft.scenario("sim/perf/c", tags="perf")
            ft.scenario("sim/movement/d", tags="movement", extra_header="--! profiles: fu\n")
            ft.scenario("client/tools/shot", tags="")
            ctx = ft.ctx()
            all_sc = scenarios.discover(ctx)
            ids = lambda **kw: sorted(s.id for s in scenarios.select(all_sc, ctx, **kw))
            self.assertEqual(ids(tier="sim"), ["sim/combat/a", "sim/combat/b"])
            self.assertEqual(ids(tier="sim", exclude_slow=True), ["sim/combat/a"])
            self.assertEqual(ids(tags=["perf"]), ["sim/perf/c"])
            self.assertEqual(ids(tags=["combat", "!smoke"]), ["sim/combat/b"])
            self.assertEqual(ids(filters=["sim/combat"]), ["sim/combat/a", "sim/combat/b"])
            self.assertEqual(ids(filters=["*/a"]), ["sim/combat/a"])
            self.assertEqual(ids(filters=["sim/perf/c"]), ["sim/perf/c"])
            self.assertEqual(ids(tier="client"), [])
            self.assertEqual(ids(filters=["client/tools/shot"]), ["client/tools/shot"])
        finally:
            ft.cleanup()


class GlobTest(unittest.TestCase):
    def test_glob(self):
        m = util.path_matches
        self.assertTrue(m("source/game/StarProjectile.cpp", "source/game/StarProjectile*"))
        self.assertFalse(m("source/game/items/StarProjectile.cpp", "source/game/StarProjectile*"))
        self.assertTrue(m("source/rendering/a/b.cpp", "source/rendering/**"))
        self.assertTrue(m("a.monstertype", "**/*.monstertype"))
        self.assertTrue(m("assets/opensb/monsters/x/a.monstertype", "**/*.monstertype"))
        self.assertTrue(m("x/a.patch3", "**/*.patch?"))
        self.assertTrue(m("source/x.cpp", "source/x.{cpp,hpp}"))


class AssetsDiffTest(unittest.TestCase):
    def test_report_shapes(self):
        a = assetsdiff.read_report({"failures": [{"kind": "monsters", "name": "poptop", "error": "x"}]})
        b = assetsdiff.read_report([{"type": "monsters", "id": "poptop", "ok": False}, {"kind": "items", "name": "ok", "ok": True}])
        c = assetsdiff.read_report({"failures": {"monsters": ["poptop"]}})
        d = assetsdiff.read_report(["monsters:poptop"])
        for r in (a, b, c, d):
            self.assertEqual([assetsdiff.key(x) for x in r], ["monsters:poptop"])

    def test_known_and_diff(self):
        fails = assetsdiff.read_report({"results": [{"kind": "m", "name": "a", "ok": False, "error": "e1"},
                                                    {"kind": "m", "name": "b", "ok": False}]})
        for known in (["m:a", "m:z"], {"known": [{"kind": "m", "name": "a"}, "m:z"]}, {"vanilla": ["m:a", "m:z"]}):
            k = assetsdiff.read_known(known, "vanilla")
            new, old, fixed = assetsdiff.diff(fails, k)
            self.assertEqual([x["name"] for x in new], ["b"])
            self.assertEqual([x["name"] for x in old], ["a"])
            self.assertEqual(fixed, ["m:z"])
        self.assertEqual(assetsdiff.read_known({"fu": ["m:a"]}, "vanilla"), set())
        made = assetsdiff.make_known(fails, "vanilla", {"fu": ["x:y"]})
        self.assertEqual(sorted(made), ["fu", "vanilla"])
        self.assertEqual(assetsdiff.read_known(made, "vanilla"), {"m:a", "m:b"})


class PerfCompareTest(unittest.TestCase):
    def test_compare(self):
        agg = perf.aggregate([{"frame_ms": 10, "fps": 60, "x": 5}, {"frame_ms": 13, "fps": 58, "x": 5},
                              {"frame_ms": 12, "fps": 59, "x": 5}])
        self.assertEqual(agg["frame_ms"]["median"], 12)
        base = {"scenarios": {"perf/a": {"frame_ms": {"value": 10, "tolerance": 10},
                                         "fps": {"value": 50, "tolerance": 5}}}}
        r = {x["metric"]: x for x in perf.compare("perf/a", agg, base)}
        self.assertEqual(r["frame_ms"]["status"], "regressed")
        self.assertEqual(r["frame_ms"]["better"], "lower")
        self.assertEqual(r["fps"]["status"], "improved")
        self.assertEqual(r["x"]["status"], "new")
        self.assertTrue(r["frame_ms"]["noisy"])  # 30% spread > 10% tolerance
        base2 = {"scenarios": {"perf/a": {"frame_ms": {"value": 11.5, "tolerance": 10}}}}
        r2 = {x["metric"]: x for x in perf.compare("perf/a", agg, base2)}
        self.assertEqual(r2["frame_ms"]["status"], "pass")
        self.assertEqual(perf.guess_direction("items"), "either")
        self.assertEqual(perf.guess_direction("tick_ms"), "lower")
        self.assertEqual(perf.guess_direction("fps"), "higher")


if __name__ == "__main__":
    unittest.main()
