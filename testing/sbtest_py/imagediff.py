"""Screenshot comparison with numpy: per-channel tolerance, changed-pixel %, a downscaled
(box-blurred) comparison that ignores single-pixel noise, and diff images for humans/LLMs."""
import os

import numpy as np
from PIL import Image

from . import util

DEFAULTS = {"channelTolerance": 24, "maxChangedPercent": 1.0, "blurFactor": 4, "blurTolerance": 20,
            "maxBlurChangedPercent": 0.1, "ignoreRegions": []}


def thresholds(config, sid, shot):
    t = dict(DEFAULTS)
    if config:
        t.update(config.get("default", {}))
        sc = config.get("scenarios", {})
        t.update(sc.get(sid, {}))
        t.update(sc.get("%s:%s" % (sid, shot), {}))
    return t


def load_config(ctx):
    return util.read_json(os.path.join(ctx.testing, "visual.json"), {}) or {}


def _load(path):
    with Image.open(path) as im:
        return np.array(im.convert("RGBA"), dtype=np.int16)


def _block_mean(a, f):
    if f <= 1:
        return a.astype(np.float32)
    h, w = (a.shape[0] // f) * f, (a.shape[1] // f) * f
    a = a[:h, :w].astype(np.float32)
    return a.reshape(h // f, f, w // f, f, a.shape[2]).mean(axis=(1, 3))


def compare(baseline_path, current_path, thr, out_prefix=None):
    """-> dict(ok, reason, changedPercent, blurChangedPercent, maxDelta, size, images{})."""
    res = {"baseline": baseline_path, "current": current_path, "thresholds": thr, "images": {}}
    a, b = _load(baseline_path), _load(current_path)
    if a.shape != b.shape:
        res.update(ok=False, reason="size differs: baseline %dx%d, current %dx%d"
                   % (a.shape[1], a.shape[0], b.shape[1], b.shape[0]),
                   changedPercent=100.0, blurChangedPercent=100.0, maxDelta=255)
        if out_prefix:
            res["images"]["sideBySide"] = _side_by_side(a, b, None, out_prefix)
        return res
    mask = np.ones(a.shape[:2], dtype=bool)
    for x, y, w, h in thr.get("ignoreRegions") or []:
        mask[max(0, y):y + h, max(0, x):x + w] = False
    delta = np.abs(a - b)
    pix = delta.max(axis=2)
    pix = np.where(mask, pix, 0)
    n = max(1, int(mask.sum()))
    changed = (pix > thr["channelTolerance"])
    changed_pct = 100.0 * changed.sum() / n
    f = int(thr.get("blurFactor", 4))
    am = np.where(mask[..., None], a, 0)
    bm = np.where(mask[..., None], b, 0)
    bd = np.abs(_block_mean(am, f) - _block_mean(bm, f)).max(axis=2)
    blur_changed = bd > thr["blurTolerance"]
    blur_pct = 100.0 * blur_changed.sum() / max(1, blur_changed.size)
    reasons = []
    if blur_pct > thr["maxBlurChangedPercent"]:
        reasons.append("%.3f%% of %dx%d blocks changed > %.3f%%" % (blur_pct, f, f, thr["maxBlurChangedPercent"]))
    if changed_pct > thr["maxChangedPercent"]:
        reasons.append("%.3f%% of pixels changed > %.3f%%" % (changed_pct, thr["maxChangedPercent"]))
    res.update(ok=not reasons, reason="; ".join(reasons) or "within tolerance",
               changedPercent=round(float(changed_pct), 4), blurChangedPercent=round(float(blur_pct), 4),
               maxDelta=int(pix.max()), size=[int(a.shape[1]), int(a.shape[0])])
    if changed.any():
        ys, xs = np.nonzero(changed)
        res["changedBox"] = [int(xs.min()), int(ys.min()), int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1)]
    if out_prefix and (not res["ok"] or changed.any()):
        heat = _heatmap(b, pix, changed)
        hp = out_prefix + ".diff.png"
        Image.fromarray(heat).save(hp)
        res["images"]["heatmap"] = hp
        res["images"]["sideBySide"] = _side_by_side(a, b, heat, out_prefix)
    return res


def _heatmap(cur, pix, changed):
    """Dimmed grayscale of the current image with changes painted yellow->red by magnitude."""
    rgb = cur[..., :3].astype(np.float32)
    gray = (rgb @ np.array([0.299, 0.587, 0.114], dtype=np.float32)) * 0.35
    out = np.repeat(gray[..., None], 3, axis=2)
    mag = np.clip(pix.astype(np.float32) / 128.0, 0, 1)
    sel = pix > 0
    out[sel, 0] = 255
    out[sel, 1] = np.where(changed[sel], 255 * (1 - mag[sel]), 120)
    out[sel, 2] = np.where(changed[sel], 0, 120)
    return np.clip(out, 0, 255).astype(np.uint8)


def _side_by_side(a, b, heat, out_prefix):
    tiles = [a[..., :3].astype(np.uint8), b[..., :3].astype(np.uint8)]
    if heat is not None:
        tiles.append(heat)
    h = max(t.shape[0] for t in tiles)
    gap = 6
    w = sum(t.shape[1] for t in tiles) + gap * (len(tiles) - 1)
    canvas = np.full((h, w, 3), 40, dtype=np.uint8)
    x = 0
    for t in tiles:
        canvas[:t.shape[0], x:x + t.shape[1]] = t
        x += t.shape[1] + gap
    p = out_prefix + ".side.png"
    Image.fromarray(canvas).save(p)
    return p
