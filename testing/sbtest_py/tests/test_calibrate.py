import os
import tempfile
import unittest

import numpy as np
from PIL import Image

from sbtest_py import calibrate, imagediff


def _png(path, arr):
    Image.fromarray(arr.astype(np.uint8)).save(path)


class CalibrateTest(unittest.TestCase):
    def test_cells_to_regions_merges_runs_and_rows(self):
        g = np.zeros((4, 6), dtype=bool)
        g[1:3, 2:5] = True   # a 3x2 block of cells
        g[0, 0] = True       # a single cell
        regs = sorted(calibrate.cells_to_regions(g))
        C = calibrate.CELL
        self.assertEqual(regs, sorted([[0, 0, C, C], [2 * C, C, 3 * C, 2 * C]]))

    def test_dilate_grows_by_one_cell(self):
        g = np.zeros((5, 5), dtype=bool)
        g[2, 2] = True
        d = calibrate.dilate(g, 1)
        self.assertEqual(int(d.sum()), 5)  # plus-shaped
        self.assertTrue(d[1, 2] and d[3, 2] and d[2, 1] and d[2, 3])

    def test_noise_only_where_runs_differ_and_masked_compare_passes(self):
        with tempfile.TemporaryDirectory() as d:
            base = np.full((128, 128, 3), 100, dtype=np.uint8)
            noisy = base.copy()
            noisy[0:20, 0:20] = 250           # "idle animation" in the top-left
            a, b = os.path.join(d, "a.png"), os.path.join(d, "b.png")
            _png(a, base)
            _png(b, noisy)
            grid, _ = calibrate.noisy_cells(a, [b], 24)
            self.assertTrue(grid[0, 0])
            self.assertFalse(grid[3, 3])
            thr = dict(imagediff.DEFAULTS)
            thr["ignoreRegions"] = calibrate.cells_to_regions(grid)
            self.assertTrue(imagediff.compare(a, b, thr)["ok"])
            # a real regression outside the masked cells must still fail
            broken = noisy.copy()
            broken[90:128, 90:128] = 0
            c = os.path.join(d, "c.png")
            _png(c, broken)
            self.assertFalse(imagediff.compare(a, c, thr)["ok"])


if __name__ == "__main__":
    unittest.main()
