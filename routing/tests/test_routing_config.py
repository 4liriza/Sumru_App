"""Unit tests for TS 9111 edge classification, directional slopes, curb heights, and polygon single-source sync."""

import json
import re
import sys
import unittest
from pathlib import Path

ROUTING_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = ROUTING_ROOT.parent
sys.path.insert(0, str(ROUTING_ROOT / "scripts"))

import import_to_pgrouting as imp  # noqa: E402


class RoutingConfigAndClassificationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cfg = json.loads((ROUTING_ROOT / "config" / "thresholds_ts9111.json").read_text(encoding="utf-8"))

    def test_seed_sql_and_geojson_polygon_are_identical(self):
        ring, _ = imp.load_polygon_geojson(ROUTING_ROOT / "config" / "ktu_kanuni_polygon.geojson")
        seed_sql = (REPO_ROOT / "supabase" / "seed.sql").read_text(encoding="utf-8")
        m = re.search(r"POLYGON\(\(([^)]+)\)\)", seed_sql)
        self.assertIsNotNone(m, "POLYGON WKT not found in supabase/seed.sql")
        seed_ring = [
            [round(float(part.split()[0]), 6), round(float(part.split()[1]), 6)]
            for part in m.group(1).split(",")
        ]
        geo_ring = [[round(float(lon), 6), round(float(lat), 6)] for lon, lat in ring]
        self.assertEqual(seed_ring, geo_ring, "supabase/seed.sql and ktu_kanuni_polygon.geojson boundaries diverged!")

    def test_rpc_settings_present_in_config(self):
        rpc = self.cfg["rpc_settings"]
        self.assertGreater(rpc["max_snap_distance_m"], 0)
        self.assertGreater(rpc["walking_speed_m_per_min"]["hareket_kisitli"], 0)
        self.assertGreater(rpc["walking_speed_m_per_min"]["standart"], 0)

    def test_signed_slope_uphill_costs_more_than_downhill(self):
        # +6.5% difficult slope: forward (uphill) > reverse (downhill)
        res_up = imp.classify_edge({"highway": "footway", "incline": "+6.5%"}, self.cfg)
        self.assertEqual(res_up["slope_pct"], 6.5)
        self.assertEqual(res_up["status"], "difficult")
        self.assertGreater(res_up["fwd_mult"], res_up["rev_mult"])

        # -6.5% difficult slope: reverse (uphill) > forward (downhill)
        res_dn = imp.classify_edge({"highway": "footway", "incline": "-6.5%"}, self.cfg)
        self.assertEqual(res_dn["slope_pct"], -6.5)
        self.assertGreater(res_dn["rev_mult"], res_dn["fwd_mult"])

        # >8.0% impassable in both directions (TS 9111)
        res_steep = imp.classify_edge({"highway": "footway", "incline": "+9.5%"}, self.cfg)
        self.assertEqual(res_steep["status"], "impassable")
        self.assertEqual(res_steep["fwd_mult"], -1.0)
        self.assertEqual(res_steep["rev_mult"], -1.0)

    def test_curb_and_step_height_thresholds(self):
        # 5 cm curb without ramp -> impassable (> 3.1 cm)
        res_high = imp.classify_edge({"highway": "footway", "kerb:height": "5 cm"}, self.cfg)
        self.assertEqual(res_high["curb_height_cm"], 5.0)
        self.assertEqual(res_high["status"], "impassable")
        self.assertEqual(res_high["fwd_mult"], -1.0)

        # 2 cm curb without ramp -> difficult (> 1.3 cm, <= 3.0 cm)
        res_mid = imp.classify_edge({"highway": "footway", "kerb:height": "2 cm"}, self.cfg)
        self.assertEqual(res_mid["curb_height_cm"], 2.0)
        self.assertEqual(res_mid["status"], "difficult")

        # 2 cm curb WITH ramp -> passable (<= 3.0 cm with ramp)
        res_ramp = imp.classify_edge({"highway": "footway", "kerb:height": "2 cm", "ramp": "yes"}, self.cfg)
        self.assertEqual(res_ramp["status"], "passable")

        # Qualitative kerb=raised -> 15 cm -> impassable
        res_raised = imp.classify_edge({"highway": "footway", "kerb": "raised"}, self.cfg)
        self.assertEqual(res_raised["curb_height_cm"], 15.0)
        self.assertEqual(res_raised["status"], "impassable")


if __name__ == "__main__":
    unittest.main()
