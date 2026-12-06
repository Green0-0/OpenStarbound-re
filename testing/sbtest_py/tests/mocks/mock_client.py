#!/usr/bin/env python3
"""Mock dist/starbound in client test mode: reads SBTEST_CLIENT_CONFIG, renders a synthetic
screenshot (Pillow) and writes result.json. Directives (in the scenario file, `--@mock:`):
  shot=<name> color=r,g,b noise=<n pixels> square=x,y,w,h status=pass|crash|hang"""
import json
import os
import random
import signal
import sys
import time

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mock_tool import directives  # noqa: E402


def main():
    cfg = json.load(open(os.environ["SBTEST_CLIENT_CONFIG"]))
    boot = sys.argv[sys.argv.index("-bootconfig") + 1]
    d, _ = directives(cfg["scenario"], boot)
    d = d or {}
    out_dir = cfg["outDir"]
    open(os.path.join(out_dir, "starbound.log"), "a").write("[00:00:00.000] [Info] mock client %s\n" % os.environ.get("SDL_VIDEODRIVER"))
    status = d.get("status", "pass")
    if status == "hang":
        time.sleep(3600)
    if status == "crash":
        os.kill(os.getpid(), signal.SIGABRT)
    w, h = cfg.get("windowSize", [320, 180])
    color = tuple(int(x) for x in d.get("color", "40,80,160").split(","))
    im = Image.new("RGBA", (w, h), color + (255,))
    dr = ImageDraw.Draw(im)
    if "square" in d:
        x, y, sw, sh = (int(v) for v in d["square"].split(","))
        dr.rectangle([x, y, x + sw - 1, y + sh - 1], fill=(250, 250, 30, 255))
    rnd = random.Random(int(d.get("noiseseed", "1")))
    for _ in range(int(d.get("noise", "0"))):
        im.putpixel((rnd.randrange(w), rnd.randrange(h)), (255, 255, 255, 255))
    shot = cfg.get("params", {}).get("name") or d.get("shot", "main")
    os.makedirs(os.path.join(out_dir, "shots"), exist_ok=True)
    im.save(os.path.join(out_dir, "shots", shot + ".png"))
    res = {"scenario": cfg["scenario"], "id": cfg["scenario"][len("/sbtest/scenarios/"):-4], "host": "client",
           "status": "pass", "seed": cfg["seed"], "ticks": 10, "wallSeconds": 0.1,
           "checks": [{"name": "rendered", "ok": True, "msg": "", "tick": 5}], "metrics": {},
           "artifacts": [{"type": "screenshot", "name": shot, "path": "shots/%s.png" % shot}],
           "log": ["params=%s" % json.dumps(cfg.get("params"), sort_keys=True), "world=%s" % json.dumps(cfg.get("world"))],
           "error": None}
    json.dump(res, open(os.path.join(out_dir, "result.json"), "w"))
    sys.exit(0)


if __name__ == "__main__":
    main()
