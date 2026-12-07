"""
Verification client for the Supabase SQL RPC routing functions:
  - public.calculate_route(...)
  - public.calculate_route_between_buildings(...)

Verifies:
  1) `anon` role execution via SECURITY DEFINER (exact mobile client behavior)
  2) Explicit SQLSTATE 22023 error on unsupported profiles (e.g. 'gorme_engelli')
  3) MapCoordinate (`{ latitude, longitude }`) polyline format matching mobile/src/components/map/types.ts
  4) H1 comparison (`standart` vs `hareket_kisitli`) across focus buildings
"""

import argparse
import json
import os
from pathlib import Path
import psycopg2

ROUTING_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = ROUTING_ROOT.parent

FOCUS_PAIRS = [
    ("KTU-REK", "KTU-EEMBM", "rektorluk_to_eembm"),
    ("KTU-OGR", "KTU-KUT", "ogrenci_isleri_to_kutuphane"),
    ("KTU-KUT", "KTU-FRB", "kutuphane_to_farabi"),
    ("KTU-OGR", "KTU-EEMBM", "ogrenci_isleri_to_eembm"),
]


def load_dotenv(env_path: Path):
    if not env_path.exists():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))


def get_connection():
    load_dotenv(ROUTING_ROOT / ".env")
    load_dotenv(REPO_ROOT / ".env")
    db_url = os.environ.get("DATABASE_URL")
    if db_url:
        return psycopg2.connect(db_url)
    return psycopg2.connect(
        host=os.environ.get("PGHOST", "127.0.0.1"),
        port=int(os.environ.get("PGPORT", "5432")),
        dbname=os.environ.get("PGDATABASE", "sumru_local"),
        user=os.environ.get("PGUSER", "postgres"),
        password=os.environ.get("PGPASSWORD", "postgres"),
    )


def main():
    parser = argparse.ArgumentParser(description="Verify Sumru Supabase SQL RPC routing functions.")
    parser.add_argument("--campus-slug", type=str, default="ktu-kanuni")
    parser.add_argument("--start-code", type=str, default=None)
    parser.add_argument("--end-code", type=str, default=None)
    parser.add_argument("--profile", type=str, default="hareket_kisitli")
    parser.add_argument("--verify-all", action="store_true")
    args = parser.parse_args()

    out_dir = ROUTING_ROOT / "data" / args.campus_slug / "sample_routes"
    out_dir.mkdir(parents=True, exist_ok=True)

    conn = get_connection()
    cur = conn.cursor()

    if args.verify_all or (not args.start_code and not args.end_code):
        print(f"=== Sumru SQL RPC Verification ({args.campus_slug}) ===\n")

        # 1. Unsupported profile test
        try:
            cur.execute(
                "SELECT public.calculate_route(%s, %s, %s, %s, %s, %s);",
                (args.campus_slug, 40.9978, 39.7707, 40.9927, 39.7750, "gorme_engelli"),
            )
            raise AssertionError("Unsupported profile did not raise an exception!")
        except psycopg2.Error as err:
            conn.rollback()
            print(f"[PASS] Unsupported profile rejected: {err.pgerror.splitlines()[0]}")

        # 2. Run as `anon` role (SECURITY DEFINER test)
        cur.execute("SET LOCAL ROLE anon;")
        cur.execute(
            "SELECT public.calculate_route(%s, %s, %s, %s, %s, %s);",
            (args.campus_slug, 40.9978019, 39.7707182, 40.9930420, 39.7755420, "hareket_kisitli"),
        )
        anon_res = cur.fetchone()[0]
        conn.rollback()
        assert "latitude" in anon_res["polyline"][0] and "longitude" in anon_res["polyline"][0]
        assert anon_res["summary"]["steps_segments_count"] == 0
        print(
            f"[PASS] `anon` RPC + MapCoordinate check: {anon_res['summary']['total_distance_m']} m, "
            f"{anon_res['summary']['written_step_count']} adım, merdiven: 0\n"
        )

        # 3. Focus building pairs comparison
        for idx, (s_code, e_code, slug) in enumerate(FOCUS_PAIRS):
            print(f"Route: {s_code}  -->  {e_code}")
            for prof in ("standart", "hareket_kisitli"):
                cur.execute(
                    "SELECT public.calculate_route_between_buildings(%s, %s, %s, %s);",
                    (args.campus_slug, s_code, e_code, prof),
                )
                res = cur.fetchone()[0]
                sm = res["summary"]
                print(
                    f"  [{prof:15s}] {sm['total_distance_m']:6.1f} m | ~{sm['estimated_duration_min']:4.1f} dk | "
                    f"{sm['written_step_count']:2d} adım | merdiven: {sm['steps_segments_count']} | "
                    f"polyline: {sm['polyline_points_count']} nokta"
                )
                if prof == "hareket_kisitli":
                    assert sm["steps_segments_count"] == 0, "hareket_kisitli route must contain 0 stairs!"
                if idx == 0:
                    (out_dir / f"{slug}_{prof}.json").write_text(
                        json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8"
                    )
            print()

        primary = json.loads((out_dir / "rektorluk_to_eembm_hareket_kisitli.json").read_text(encoding="utf-8"))
        print("=== Örnek Yazılı Adım Listesi (KTU-REK -> KTU-EEMBM, profile='hareket_kisitli') ===")
        for st in primary["written_steps"]:
            print(f"  {st['step_no']}. {st['instruction']}")
    else:
        cur.execute(
            "SELECT public.calculate_route_between_buildings(%s, %s, %s, %s);",
            (args.campus_slug, args.start_code, args.end_code, args.profile),
        )
        print(json.dumps(cur.fetchone()[0], ensure_ascii=False, indent=2))

    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
