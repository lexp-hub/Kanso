import importlib.machinery
import importlib.util
import sys
import unittest
from pathlib import Path

TILER_PATH = Path(__file__).resolve().parent.parent / "bin" / "kanso-tiler"
loader = importlib.machinery.SourceFileLoader("kanso_tiler", str(TILER_PATH))
spec = importlib.util.spec_from_loader("kanso_tiler", loader)
assert spec is not None
kanso_tiler = importlib.util.module_from_spec(spec)
sys.modules["kanso_tiler"] = kanso_tiler
loader.exec_module(kanso_tiler)


class TestKansoTiler(unittest.TestCase):
    def test_compute_workarea_with_reserved_and_scale(self):
        monitor = {
            "x": 0,
            "y": 0,
            "width": 3840,
            "height": 2160,
            "scale": 2.0,
            "transform": 0,
            "reserved": [0, 38, 0, 0],
        }
        wa = kanso_tiler.compute_workarea(monitor, gap_out=10)
        self.assertEqual(wa, kanso_tiler.Rect(10, 48, 1900, 1022))

    def test_compute_snap_rect_halves_and_quarters(self):
        wa = kanso_tiler.Rect(10, 48, 1900, 1022)
        left = kanso_tiler.compute_snap_rect(wa, "left", gap_in=8)
        right = kanso_tiler.compute_snap_rect(wa, "right", gap_in=8)
        self.assertEqual(left.x, 10)
        self.assertEqual(left.w, 946)
        self.assertEqual(right.x, 10 + 946 + 8)
        self.assertEqual(left.w + 8 + right.w, wa.w)
        self.assertEqual(left.h, wa.h)

        tl = kanso_tiler.compute_snap_rect(wa, "top-left", gap_in=8)
        br = kanso_tiler.compute_snap_rect(wa, "bottom-right", gap_in=8)
        self.assertEqual(tl.w, left.w)
        self.assertEqual(br.x, right.x)
        self.assertEqual(tl.h + 8 + br.h, wa.h)

    def test_kanso_snap_transitions(self):
        self.assertEqual(kanso_tiler.next_snap_action("floating", "left"), "left")
        self.assertEqual(kanso_tiler.next_snap_action("left", "right"), "floating")
        self.assertEqual(kanso_tiler.next_snap_action("right", "left"), "floating")
        self.assertEqual(kanso_tiler.next_snap_action("maximized", "down"), "floating")
        self.assertEqual(kanso_tiler.next_snap_action("left", "down"), "floating")
        self.assertEqual(kanso_tiler.next_snap_action("floating", "down"), "noop")
        self.assertEqual(kanso_tiler.next_snap_action("floating", "up"), "maximized")
        self.assertEqual(kanso_tiler.next_snap_action("left", "up"), "maximized")


if __name__ == "__main__":
    unittest.main()
