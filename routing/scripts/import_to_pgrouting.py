"""
Config-driven OSM -> Supabase/PostgreSQL `routing` schema importer.

Aligned 1:1 with Ali's `supabase/migrations/20261203000000_init_schema.sql` and
`supabase/docs/er_diagram.png`:
  - Extensions live in the `extensions` schema (`extensions.geometry`, `extensions.pgr_*`).
  - Resolves campus UUID from `public.campuses` via `slug` (e.g. 'ktu-kanuni').
  - Writes into `routing.osm_import_runs`, `routing.raw_edges`,
    `routing.outdoor_nodes`, `routing.outdoor_edges`, `routing.campus_graph_meta`.
  - Seeds the curated 5 focus buildings & entrances into `public.buildings` and
    `public.building_entrances` and links `routing.outdoor_nodes.entrance_id`.
  - Uses strictly parameterized SQL queries and loads credentials from `.env` / `DATABASE_URL`.

Usage (Local dev against Ali's real migrations + seed):
  python routing/scripts/import_to_pgrouting.py --local-dev

Usage (Supabase with DATABASE_URL in routing/.env):
  python routing/scripts/import_to_pgrouting.py \
      --polygon routing/config/ktu_kanuni_polygon.geojson \
      --thresholds routing/config/thresholds_ts9111.json
"""

import argparse
import json
import math
import os
import re
from collections import Counter
from pathlib import Path
import psycopg2
from psycopg2.extras import execute_values

ROUTING_ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = ROUTING_ROOT.parent
SQL_DIR = ROUTING_ROOT / "sql"
SUPABASE_DIR = REPO_ROOT / "supabase"

DEFAULT_POLYGON = ROUTING_ROOT / "config" / "ktu_kanuni_polygon.geojson"
DEFAULT_THRESHOLDS = ROUTING_ROOT / "config" / "thresholds_ts9111.json"
MIGRATIONS_DIR = SUPABASE_DIR / "migrations"


def load_dotenv(env_path: Path):
    if not env_path.exists():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))


def get_connection(dbname_override: str | None = None):
    load_dotenv(ROUTING_ROOT / ".env")
    load_dotenv(REPO_ROOT / ".env")
    db_url = os.environ.get("DATABASE_URL")
    if db_url and dbname_override is None:
        return psycopg2.connect(db_url)
    return psycopg2.connect(
        host=os.environ.get("PGHOST", "127.0.0.1"),
        port=int(os.environ.get("PGPORT", "5432")),
        dbname=dbname_override or os.environ.get("PGDATABASE", "sumru_local"),
        user=os.environ.get("PGUSER", "postgres"),
        password=os.environ.get("PGPASSWORD", "postgres"),
    )


def ensure_local_database():
    if os.environ.get("DATABASE_URL"):
        return
    target_db = os.environ.get("PGDATABASE", "sumru_local")
    conn = get_connection(dbname_override="postgres")
    conn.autocommit = True
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM pg_database WHERE datname = %s;", (target_db,))
    if not cur.fetchone():
        cur.execute(f'CREATE DATABASE "{target_db}";')
        print(f"Created local database '{target_db}'.")
    cur.close()
    conn.close()


def load_polygon_geojson(path: Path):
    data = json.loads(path.read_text(encoding="utf-8"))
    feat = data["features"][0] if data.get("type") == "FeatureCollection" else data
    return feat["geometry"]["coordinates"][0], (feat.get("properties") or {})


def parse_width_cm(raw: str | None) -> float | None:
    if not raw:
        return None
    s = str(raw).strip().lower().replace(",", ".")
    m = re.search(r"(\d+(?:\.\d+)?)\s*(cm|m|mm)?", s)
    if not m:
        return None
    val = float(m.group(1))
    unit = m.group(2)
    if unit == "cm":
        return val
    if unit == "mm":
        return val / 10.0
    return val * 100.0 if val < 20 else val


def parse_incline_percent(raw: str | None, cfg: dict | None = None) -> float | None:
    """Parse signed OSM incline tag (+ = uphill in way direction, - = downhill)."""
    if not raw:
        return None
    s = str(raw).strip().lower().replace(",", ".")
    sdm = (cfg or {}).get("slope_direction_multipliers", {})
    qual_pct = float(sdm.get("qualitative_incline_percent", 6.0))
    if s in ("up", "steep"):
        return qual_pct
    if s == "down":
        return -qual_pct
    if s in ("0", "0%", "flat", "level", "no"):
        return 0.0
    m = re.search(r"([+-]?\d+(?:\.\d+)?)\s*%", s)
    if m:
        return round(float(m.group(1)), 2)
    m_deg = re.search(r"([+-]?\d+(?:\.\d+)?)\s*(?:°|deg)", s)
    if m_deg:
        deg = float(m_deg.group(1))
        sign = -1.0 if deg < 0 else 1.0
        return round(sign * math.tan(math.radians(abs(deg))) * 100.0, 2)
    return None


def parse_curb_height_cm(props: dict, cfg: dict) -> float | None:
    """Parse curb / step height in cm from OSM kerb:height, curb:height, step:height, or kerb tags."""
    for key in ("kerb:height", "curb:height", "step:height", "barrier:height"):
        raw = props.get(key)
        if raw:
            val = parse_width_cm(raw)
            if val is not None:
                return round(val, 2)
    kerb_tag = (props.get("kerb") or props.get("curb") or "").strip().lower()
    if kerb_tag:
        defaults = cfg.get("kerb_height_cm_defaults", {})
        if kerb_tag in defaults:
            return float(defaults[kerb_tag])
    return None


def parse_bool_tag(val: str | None) -> bool | None:
    if not val:
        return None
    v = str(val).strip().lower()
    if v in ("yes", "true", "1", "both", "left", "right"):
        return True
    if v in ("no", "false", "0"):
        return False
    return None


def classify_edge(props: dict, cfg: dict):
    rt = cfg["routing_thresholds"]
    cm = cfg["cost_multipliers"]
    sdm = cfg.get("slope_direction_multipliers", {})
    highway = (props.get("highway") or "").lower()
    wheelchair = (props.get("wheelchair") or "").lower()
    ramp = (props.get("ramp") or props.get("ramp:wheelchair") or "").lower()

    is_stairs = highway in set(rt.get("blocked_features", ["steps", "stairs"]))
    has_ramp = ramp in ("yes", "wheelchair", "separate")
    width_cm = parse_width_cm(props.get("width"))
    slope_pct = parse_incline_percent(props.get("incline"), cfg)
    abs_slope = abs(slope_pct) if slope_pct is not None else None
    curb_height_cm = parse_curb_height_cm(props, cfg)

    step_rt = rt["step_height_cm"]
    curb_impassable = (
        curb_height_cm is not None
        and curb_height_cm >= float(step_rt["impassable_min"])
        and not has_ramp
    )
    curb_difficult = (
        curb_height_cm is not None
        and not curb_impassable
        and curb_height_cm > float(step_rt["no_ramp_passable_max"])
        and (not has_ramp or curb_height_cm > float(step_rt["with_ramp_passable_max"]))
    )

    if is_stairs and not has_ramp:
        status = "impassable"
    elif wheelchair == "no":
        status = "impassable"
    elif width_cm is not None and width_cm <= float(rt["width_cm"]["impassable_max"]):
        status = "impassable"
    elif abs_slope is not None and abs_slope >= float(rt["incline_percent"]["impassable_min"]):
        status = "impassable"
    elif curb_impassable:
        status = "impassable"
    elif (
        wheelchair == "limited"
        or (width_cm is not None and width_cm < float(rt["width_cm"]["passable_min"]))
        or (abs_slope is not None and abs_slope > float(rt["incline_percent"]["passable_max"]))
        or curb_difficult
    ):
        status = "difficult"
    elif (
        wheelchair == "yes"
        or width_cm is not None
        or slope_pct is not None
        or curb_height_cm is not None
    ):
        status = "passable"
    else:
        status = "unknown"

    # Compute directional wheelchair multipliers (uphill > downhill for non-zero signed slopes)
    if status == "impassable":
        fwd_mult = float(cm["impassable"])
        rev_mult = float(cm["impassable"])
    else:
        base_mult = float(cm[status])
        fwd_mult = base_mult
        rev_mult = base_mult
        if slope_pct is not None and slope_pct != 0.0:
            is_difficult_slope = abs_slope > float(rt["incline_percent"]["passable_max"])
            up_mult = float(
                sdm.get("uphill_difficult", 3.0) if is_difficult_slope else sdm.get("uphill_passable", 1.15)
            )
            down_mult = float(
                sdm.get("downhill_difficult", 2.0) if is_difficult_slope else sdm.get("downhill_passable", 1.0)
            )
            if slope_pct > 0:
                # source -> target is uphill; target -> source is downhill
                fwd_mult = max(base_mult, up_mult) if not is_difficult_slope else up_mult
                rev_mult = down_mult if (status == "difficult" and not curb_difficult and not (width_cm is not None and width_cm < float(rt["width_cm"]["passable_min"]))) else max(base_mult, down_mult)
            else:
                # source -> target is downhill; target -> source is uphill
                fwd_mult = down_mult if (status == "difficult" and not curb_difficult and not (width_cm is not None and width_cm < float(rt["width_cm"]["passable_min"]))) else max(base_mult, down_mult)
                rev_mult = max(base_mult, up_mult) if not is_difficult_slope else up_mult

    has_tactile = parse_bool_tag(props.get("tactile_paving"))
    has_handrail = parse_bool_tag(props.get("handrail"))
    is_safe_crossing = (
        True
        if props.get("crossing") in ("traffic_signals", "marked", "zebra")
        or props.get("crossing:markings") in ("zebra", "yes")
        else None
    )

    confidence = (
        "med"
        if (width_cm is not None or slope_pct is not None or curb_height_cm is not None or wheelchair in ("yes", "no"))
        else "low"
    )

    return {
        "is_stairs": is_stairs,
        "slope_pct": slope_pct,
        "width_cm": width_cm,
        "curb_height_cm": curb_height_cm,
        "surface": props.get("surface"),
        "has_tactile_paving": has_tactile,
        "has_handrail": has_handrail,
        "is_safe_crossing": is_safe_crossing,
        "confidence_level": confidence,
        "status": status,
        "fwd_mult": fwd_mult,
        "rev_mult": rev_mult,
    }


def split_ways_at_intersections(features: list) -> list:
    node_usage = Counter()
    for feat in features:
        for nid in (feat["properties"].get("node_ids") or []):
            node_usage[nid] += 1

    segments = []
    for feat in features:
        coords = feat["geometry"]["coordinates"]
        props = feat["properties"]
        node_ids = props.get("node_ids")
        if not node_ids or len(node_ids) != len(coords):
            if len(coords) >= 2:
                segments.append((props, coords))
            continue

        start_idx = 0
        for i in range(1, len(coords) - 1):
            if node_usage[node_ids[i]] > 1:
                seg_coords = coords[start_idx : i + 1]
                if len(seg_coords) >= 2:
                    segments.append((props, seg_coords))
                start_idx = i
        tail = coords[start_idx:]
        if len(tail) >= 2:
            segments.append((props, tail))
    return segments


def coords_to_wkt_linestring(coords: list) -> str:
    return "LINESTRING(" + ", ".join(f"{lon} {lat}" for lon, lat in coords) + ")"


def main():
    parser = argparse.ArgumentParser(description="Import OSM pedestrian network into Ali-aligned `routing` schema.")
    parser.add_argument("--polygon", type=Path, default=DEFAULT_POLYGON)
    parser.add_argument("--campus-slug", type=str, default=None)
    parser.add_argument("--thresholds", type=Path, default=DEFAULT_THRESHOLDS)
    parser.add_argument("--data-dir", type=Path, default=None)
    parser.add_argument("--local-dev", action="store_true", help="Bootstrap local Postgres with supabase/migrations + supabase/seed.sql")
    args = parser.parse_args()

    ring, poly_props = load_polygon_geojson(args.polygon)
    campus_slug = args.campus_slug or poly_props.get("campus_slug") or args.polygon.stem.replace("_", "-")
    data_dir = args.data_dir or (ROUTING_ROOT / "data" / campus_slug)

    cfg = json.loads(args.thresholds.read_text(encoding="utf-8"))
    cm = cfg["cost_multipliers"]

    ways_fc = json.loads((data_dir / "ways.geojson").read_text(encoding="utf-8"))
    segments = split_ways_at_intersections(ways_fc["features"])
    print(f"[{campus_slug}] Split {len(ways_fc['features'])} raw OSM ways into {len(segments)} noded segments.")

    if args.local_dev:
        ensure_local_database()

    conn = get_connection()
    conn.autocommit = False
    cur = conn.cursor()

    if args.local_dev:
        cur.execute((SQL_DIR / "00_local_dev_bootstrap.sql").read_text(encoding="utf-8"))
        # Apply ALL Supabase migrations in chronological order (including Ali's RLS & hardening!)
        migration_guards = {
            "20261203000000_init_schema.sql": "SELECT to_regclass('public.campuses') IS NOT NULL;",
            "20261205000000_rls_and_auth_triggers.sql": "SELECT to_regprocedure('public.is_moderator()') IS NOT NULL;",
            "20261206000000_point_queries_storage_and_hardening.sql": "SELECT to_regprocedure('public.get_point_detail(uuid)') IS NOT NULL;",
        }
        for mig_path in sorted(MIGRATIONS_DIR.glob("*.sql")):
            guard_sql = migration_guards.get(mig_path.name)
            if guard_sql:
                cur.execute(guard_sql)
                if cur.fetchone()[0]:
                    continue
            cur.execute("SET search_path TO public, routing, extensions;")
            cur.execute(mig_path.read_text(encoding="utf-8"))
            print(f"[local-dev] Applied migration: {mig_path.name}")
        cur.execute("SET search_path TO public, routing, extensions;")
        cur.execute((SUPABASE_DIR / "seed.sql").read_text(encoding="utf-8"))
    else:
        cur.execute("SET search_path TO public, routing, extensions;")
        cur.execute("SELECT to_regclass('routing.outdoor_edges');")
        if cur.fetchone()[0] is None:
            raise RuntimeError(
                "routing.outdoor_edges bulunamadı. Önce `supabase/migrations/` altındaki migration'ları uygulayın."
            )

    cur.execute("SELECT extensions.postgis_version(), extensions.pgr_version();")
    pgis_ver, pgr_ver = cur.fetchone()
    print(f"PostGIS (extensions): {pgis_ver} | pgRouting (extensions): {pgr_ver}")

    # Lookup campus UUID from Ali's public.campuses (seeded via supabase/seed.sql)
    cur.execute("SELECT id, name FROM public.campuses WHERE slug = %s;", (campus_slug,))
    row = cur.fetchone()
    if not row:
        raise RuntimeError(f"Campus slug '{campus_slug}' not found in public.campuses. Run supabase/seed.sql first.")
    campus_uuid, campus_name = row
    print(f"Resolved public.campuses: slug='{campus_slug}' -> id={campus_uuid} ({campus_name})")

    # Read existing buildings/entrances seeded via supabase/seed.sql (do NOT write to public.buildings here)
    cur.execute(
        """
        SELECT COUNT(DISTINCT b.id), COUNT(e.id)
        FROM public.buildings b
        LEFT JOIN public.building_entrances e ON e.building_id = b.id
        WHERE b.campus_id = %s;
        """,
        (campus_uuid,),
    )
    n_bldgs, n_ents = cur.fetchone()
    print(f"Detected {n_bldgs} buildings and {n_ents} entrances in public.buildings / public.building_entrances (from supabase/seed.sql).")

    # Clear existing routing graph AND previous raw import runs for this campus (idempotent, prevents raw_edges bloat)
    cur.execute("DELETE FROM routing.outdoor_edges WHERE campus_id = %s;", (campus_uuid,))
    cur.execute("DELETE FROM routing.outdoor_nodes WHERE campus_id = %s;", (campus_uuid,))
    cur.execute("DELETE FROM routing.osm_import_runs WHERE campus_id = %s;", (campus_uuid,))

    # 1. Record import run + raw OSM edges (ER: routing.osm_import_runs, routing.raw_edges)
    overpass_query = (ways_fc.get("metadata") or {}).get(
        "overpass_query", f"polygon={args.polygon.name}; thresholds={args.thresholds.name}"
    )
    cur.execute(
        """
        INSERT INTO routing.osm_import_runs (campus_id, query_text, notes)
        VALUES (%s, %s, %s)
        RETURNING id;
        """,
        (campus_uuid, overpass_query, f"Loaded {len(ways_fc['features'])} raw OSM ways -> {len(segments)} noded edges"),
    )
    run_id = cur.fetchone()[0]

    raw_rows = [
        (
            run_id,
            f["properties"].get("osm_id"),
            json.dumps({k: v for k, v in f["properties"].items() if k != "node_ids"}, ensure_ascii=False),
            coords_to_wkt_linestring(f["geometry"]["coordinates"]),
        )
        for f in ways_fc["features"]
        if len(f["geometry"]["coordinates"]) >= 2
    ]
    execute_values(
        cur,
        "INSERT INTO routing.raw_edges (run_id, osm_id, tags, geom) VALUES %s",
        raw_rows,
        template="(%s, %s, %s::jsonb, extensions.ST_GeomFromText(%s, 4326))",
    )

    # 2. Build unique outdoor_nodes from snapped endpoints (1e-6 deg ~ 0.11 m)
    endpoint_map = {}
    for _, coords in segments:
        for lon, lat in (coords[0], coords[-1]):
            key = (round(lon, 6), round(lat, 6))
            if key not in endpoint_map:
                endpoint_map[key] = None

    sorted_keys = sorted(endpoint_map.keys())
    node_rows = [(campus_uuid, lon, lat) for lon, lat in sorted_keys]
    inserted_ids = execute_values(
        cur,
        "INSERT INTO routing.outdoor_nodes (campus_id, geom) VALUES %s RETURNING id",
        node_rows,
        template="(%s, extensions.ST_SetSRID(extensions.ST_MakePoint(%s, %s), 4326))",
        fetch=True,
    )
    for key, (nid,) in zip(sorted_keys, inserted_ids):
        endpoint_map[key] = nid

    # 3. Insert noded outdoor_edges with ER columns + directional TS 9111 config costs
    min_c = float(cm["min_edge_cost_m"])

    edge_rows = []
    for props, coords in segments:
        s_key = (round(coords[0][0], 6), round(coords[0][1], 6))
        t_key = (round(coords[-1][0], 6), round(coords[-1][1], 6))
        src_id = endpoint_map[s_key]
        tgt_id = endpoint_map[t_key]
        c_info = classify_edge(props, cfg)
        edge_rows.append((
            campus_uuid,
            src_id,
            tgt_id,
            coords_to_wkt_linestring(coords),
            c_info["is_stairs"],
            c_info["slope_pct"],
            c_info["width_cm"],
            c_info["curb_height_cm"],
            c_info["surface"],
            c_info["has_tactile_paving"],
            c_info["has_handrail"],
            c_info["is_safe_crossing"],
            "osm",
            c_info["confidence_level"],
            props.get("osm_id"),
            props.get("name"),
            props.get("highway"),
            c_info["fwd_mult"],
            c_info["rev_mult"],
        ))

    execute_values(
        cur,
        """
        INSERT INTO routing.outdoor_edges (
            campus_id, source, target, geom, length_m,
            is_stairs, slope_pct, width_cm, curb_height_cm, surface,
            has_tactile_paving, has_handrail, is_safe_crossing,
            source_type, confidence_level,
            osm_id, road_name, highway,
            cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
        )
        SELECT
            v.campus_id, v.source, v.target, v.geom, v.len_m,
            v.is_stairs, v.slope_pct, v.width_cm, v.curb_height_cm, v.surface,
            v.has_tactile_paving, v.has_handrail, v.is_safe_crossing,
            v.source_type, v.confidence_level,
            v.osm_id, v.road_name, v.highway,
            GREATEST(v.len_m::double precision, %s),
            GREATEST(v.len_m::double precision, %s),
            CASE WHEN v.fwd_mult < 0 THEN v.fwd_mult ELSE GREATEST(v.len_m::double precision, %s) * v.fwd_mult END,
            CASE WHEN v.rev_mult < 0 THEN v.rev_mult ELSE GREATEST(v.len_m::double precision, %s) * v.rev_mult END
        FROM (
            SELECT
                campus_id, source, target,
                extensions.ST_GeomFromText(wkt, 4326) AS geom,
                ROUND(extensions.ST_Length(extensions.ST_GeomFromText(wkt, 4326)::extensions.geography)::numeric, 2) AS len_m,
                is_stairs, slope_pct, width_cm, curb_height_cm, surface,
                has_tactile_paving, has_handrail, is_safe_crossing,
                source_type, confidence_level, osm_id, road_name, highway, fwd_mult, rev_mult
            FROM (VALUES %s) AS t(
                campus_id, source, target, wkt,
                is_stairs, slope_pct, width_cm, curb_height_cm, surface,
                has_tactile_paving, has_handrail, is_safe_crossing,
                source_type, confidence_level, osm_id, road_name, highway, fwd_mult, rev_mult
            )
        ) v
        """ % (min_c, min_c, min_c, min_c, "%s"),
        edge_rows,
        template="(%s::uuid,%s::bigint,%s::bigint,%s,%s::boolean,%s::numeric,%s::numeric,%s::numeric,%s,%s::boolean,%s::boolean,%s::boolean,%s,%s,%s::bigint,%s,%s,%s::double precision,%s::double precision)",
    )

    # 4. Connected components via parameterized format(%%L)
    cur.execute(
        """
        WITH cc AS (
            SELECT node, component
            FROM extensions.pgr_connectedComponents(
                format(
                    'SELECT id, source, target, cost, reverse_cost FROM routing.outdoor_edges WHERE campus_id = %%L',
                    %s
                )
            )
        )
        UPDATE routing.outdoor_nodes n
        SET raw_component_id = cc.component
        FROM cc
        WHERE n.id = cc.node AND n.campus_id = %s;

        WITH wcc AS (
            SELECT node, component
            FROM extensions.pgr_connectedComponents(
                format(
                    'SELECT id, source, target, wheelchair_cost AS cost, wheelchair_reverse_cost AS reverse_cost FROM routing.outdoor_edges WHERE campus_id = %%L AND wheelchair_cost > 0',
                    %s
                )
            )
        )
        UPDATE routing.outdoor_nodes n
        SET wheelchair_component_id = wcc.component
        FROM wcc
        WHERE n.id = wcc.node AND n.campus_id = %s;
        """,
        (campus_uuid, campus_uuid, campus_uuid, campus_uuid),
    )

    cur.execute(
        "SELECT raw_component_id, COUNT(*) FROM routing.outdoor_nodes WHERE campus_id = %s AND raw_component_id IS NOT NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 3;",
        (campus_uuid,),
    )
    raw_comps = cur.fetchall()
    main_raw = raw_comps[0][0]

    cur.execute(
        "SELECT wheelchair_component_id, COUNT(*) FROM routing.outdoor_nodes WHERE campus_id = %s AND wheelchair_component_id IS NOT NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 3;",
        (campus_uuid,),
    )
    wc_comps = cur.fetchall()
    main_wc = wc_comps[0][0]

    rpc_cfg = cfg.get("rpc_settings", {})
    max_snap_m = float(rpc_cfg.get("max_snap_distance_m", 100.0))
    same_tol_m = float(rpc_cfg.get("same_location_tolerance_m", 1.0))
    profile_speeds = rpc_cfg.get("walking_speed_m_per_min", {"hareket_kisitli": 50.0, "standart": 75.0})

    cur.execute(
        """
        INSERT INTO routing.campus_graph_meta (
            campus_id, thresholds_standard, main_raw_component_id, main_wheelchair_component_id,
            max_snap_distance_m, same_location_tolerance_m, profile_speeds_m_per_min, thresholds_config, updated_at
        ) VALUES (%s, %s, %s, %s, %s, %s, %s::jsonb, %s::jsonb, NOW())
        ON CONFLICT (campus_id) DO UPDATE SET
            thresholds_standard = EXCLUDED.thresholds_standard,
            main_raw_component_id = EXCLUDED.main_raw_component_id,
            main_wheelchair_component_id = EXCLUDED.main_wheelchair_component_id,
            max_snap_distance_m = EXCLUDED.max_snap_distance_m,
            same_location_tolerance_m = EXCLUDED.same_location_tolerance_m,
            profile_speeds_m_per_min = EXCLUDED.profile_speeds_m_per_min,
            thresholds_config = EXCLUDED.thresholds_config,
            updated_at = NOW();
        """,
        (
            campus_uuid,
            cfg.get("standard", "TS 9111"),
            main_raw,
            main_wc,
            max_snap_m,
            same_tol_m,
            json.dumps(profile_speeds, ensure_ascii=False),
            json.dumps(cfg, ensure_ascii=False),
        ),
    )

    # 5. Link nearest outdoor_nodes to public.building_entrances (ER: outdoor_nodes.entrance_id)
    cur.execute(
        """
        UPDATE routing.outdoor_nodes n
        SET entrance_id = sub.entrance_id
        FROM (
            SELECT DISTINCT ON (nn.node_id)
                nn.node_id,
                e.id AS entrance_id
            FROM public.building_entrances e
            JOIN public.buildings b ON b.id = e.building_id
            CROSS JOIN LATERAL (
                SELECT n2.id AS node_id, extensions.ST_Distance(e.location::extensions.geography, n2.geom::extensions.geography) AS d
                FROM routing.outdoor_nodes n2
                WHERE n2.campus_id = %s
                  AND (CASE WHEN e.is_accessible THEN n2.wheelchair_component_id = %s ELSE n2.raw_component_id = %s END)
                ORDER BY n2.geom <-> e.location
                LIMIT 1
            ) nn
            WHERE b.campus_id = %s
            ORDER BY nn.node_id, nn.d ASC
        ) sub
        WHERE n.id = sub.node_id;
        """,
        (campus_uuid, main_wc, main_raw, campus_uuid),
    )

    conn.commit()

    cur.execute("SELECT COUNT(*), ROUND(SUM(length_m), 1) FROM routing.outdoor_edges WHERE campus_id = %s;", (campus_uuid,))
    n_edges, total_len = cur.fetchone()
    cur.execute("SELECT COUNT(*) FROM routing.outdoor_nodes WHERE campus_id = %s;", (campus_uuid,))
    n_nodes = cur.fetchone()[0]
    cur.execute("SELECT COUNT(*) FROM routing.outdoor_edges WHERE campus_id = %s AND is_stairs = TRUE;", (campus_uuid,))
    n_stairs = cur.fetchone()[0]

    print(f"\n=== IMPORT SUMMARY ({campus_slug}) ===")
    print(f"Import run ID (routing.osm_import_runs): {run_id}")
    print(f"Raw edges (routing.raw_edges):           {len(raw_rows)}")
    print(f"Outdoor edges (routing.outdoor_edges):   {n_edges} segments ({total_len} m, stairs: {n_stairs})")
    print(f"Outdoor nodes (routing.outdoor_nodes):   {n_nodes} nodes (main raw: {raw_comps[0][1]}, main wc: {wc_comps[0][1]})")

    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
