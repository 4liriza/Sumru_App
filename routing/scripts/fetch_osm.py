"""
Polygon-parameterized OpenStreetMap fetcher for campus pedestrian networks.
Reads allowed highway filters from config/thresholds_ts9111.json and clips
strictly to the input --polygon GeoJSON (zero hardcoded coordinates).

Usage:
  python routing/scripts/fetch_osm.py --polygon routing/config/ktu_kanuni_polygon.geojson
"""

import argparse
import json
import time
from pathlib import Path
import requests

OVERPASS_ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
]

ROUTING_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_POLYGON = ROUTING_ROOT / "config" / "ktu_kanuni_polygon.geojson"
DEFAULT_THRESHOLDS = ROUTING_ROOT / "config" / "thresholds_ts9111.json"


def load_polygon_geojson(path: Path):
    data = json.loads(path.read_text(encoding="utf-8"))
    feat = data["features"][0] if data.get("type") == "FeatureCollection" else data
    geom = feat["geometry"]
    if geom["type"] != "Polygon":
        raise ValueError(f"Expected Polygon geometry, got {geom['type']}")
    return geom["coordinates"][0], (feat.get("properties") or {})


def ring_to_bbox(ring: list) -> tuple[float, float, float, float]:
    lons = [p[0] for p in ring]
    lats = [p[1] for p in ring]
    return (min(lats), min(lons), max(lats), max(lons))


def point_in_polygon(lon: float, lat: float, ring: list) -> bool:
    inside = False
    for i in range(len(ring) - 1):
        x1, y1 = ring[i]
        x2, y2 = ring[i + 1]
        if ((y1 > lat) != (y2 > lat)) and (
            lon < (x2 - x1) * (lat - y1) / (y2 - y1 + 1e-15) + x1
        ):
            inside = not inside
    return inside


def query_overpass(query: str, label: str, rounds: int = 2) -> dict:
    last_error = None
    for attempt in range(1, rounds + 1):
        for endpoint in OVERPASS_ENDPOINTS:
            try:
                print(f"[{label}] Querying {endpoint} (attempt {attempt}) ...")
                resp = requests.post(
                    endpoint,
                    data={"data": query},
                    headers={"User-Agent": "Sumru-Accessible-Routing/1.0"},
                    timeout=90,
                )
                resp.raise_for_status()
                data = resp.json()
                print(f"[{label}] Received {len(data.get('elements', []))} elements.")
                return data
            except Exception as exc:
                print(f"[{label}] Failed on {endpoint}: {exc}")
                last_error = exc
                time.sleep(3)
    raise RuntimeError(f"All Overpass endpoints failed for {label}: {last_error}")


def fetch_network(ring: list, allowed_highways: list, excluded_foot: list):
    s, w, n, e = ring_to_bbox(ring)
    hw_regex = "^(" + "|".join(allowed_highways) + ")$"
    foot_filters = "".join(f'["foot"!="{v}"]' for v in excluded_foot)
    query = (
        f'[out:json][timeout:60];('
        f'way["highway"~"{hw_regex}"]{foot_filters}({s:.6f},{w:.6f},{n:.6f},{e:.6f});'
        f');out body;>;out skel qt;'
    )
    raw = query_overpass(query, "network")

    nodes = {}
    way_elements = []
    for el in raw.get("elements", []):
        if el["type"] == "node":
            nodes[el["id"]] = (el["lon"], el["lat"])
        elif el["type"] == "way":
            way_elements.append(el)

    line_features = []
    area_features = []
    for way in way_elements:
        tags = way.get("tags", {})
        node_ids = way.get("nodes", [])
        coords = [nodes[nid] for nid in node_ids if nid in nodes]
        if len(coords) < 2 or not any(point_in_polygon(lon, lat, ring) for lon, lat in coords):
            continue

        props = dict(tags)
        props["osm_id"] = way["id"]
        props["osm_type"] = "way"
        props["node_ids"] = node_ids

        is_closed = len(coords) >= 4 and coords[0] == coords[-1]
        if tags.get("area") == "yes" and is_closed:
            area_features.append({
                "type": "Feature",
                "id": f"way/{way['id']}",
                "properties": props,
                "geometry": {"type": "Polygon", "coordinates": [coords]},
            })
            perim_props = dict(props)
            perim_props["from_area_perimeter"] = True
            line_features.append({
                "type": "Feature",
                "id": f"way/{way['id']}_perim",
                "properties": perim_props,
                "geometry": {"type": "LineString", "coordinates": coords},
            })
        else:
            line_features.append({
                "type": "Feature",
                "id": f"way/{way['id']}",
                "properties": props,
                "geometry": {"type": "LineString", "coordinates": coords},
            })

    return line_features, area_features, query


def save_geojson(path: Path, features: list, meta: dict | None = None):
    path.parent.mkdir(parents=True, exist_ok=True)
    fc = {"type": "FeatureCollection", "features": features}
    if meta:
        fc["metadata"] = meta
    path.write_text(json.dumps(fc, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Saved {len(features)} features -> {path}")


def main():
    parser = argparse.ArgumentParser(description="Fetch OSM pedestrian network for a campus polygon.")
    parser.add_argument("--polygon", type=Path, default=DEFAULT_POLYGON)
    parser.add_argument("--campus-slug", type=str, default=None)
    parser.add_argument("--thresholds", type=Path, default=DEFAULT_THRESHOLDS)
    parser.add_argument("--out-dir", type=Path, default=None)
    args = parser.parse_args()

    ring, props = load_polygon_geojson(args.polygon)
    campus_slug = args.campus_slug or props.get("campus_slug") or args.polygon.stem.replace("_", "-")
    out_dir = args.out_dir or (ROUTING_ROOT / "data" / campus_slug)

    cfg = json.loads(args.thresholds.read_text(encoding="utf-8"))
    net_filter = cfg.get("pedestrian_network_filter", {})
    allowed_highways = net_filter.get("allowed_highways", ["footway", "pedestrian", "path", "steps", "service"])
    excluded_foot = net_filter.get("excluded_foot_values", ["no"])

    lines, areas, query_text = fetch_network(ring, allowed_highways, excluded_foot)
    save_geojson(out_dir / "ways.geojson", lines, meta={"campus_slug": campus_slug, "overpass_query": query_text})
    save_geojson(out_dir / "areas.geojson", areas)


if __name__ == "__main__":
    main()
