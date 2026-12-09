"""
Generate standalone interactive HTML map preview (routing/preview_map.html).
Computes map center dynamically from the campus polygon (zero hardcoded coordinates)
and consumes `polyline` in Cem's `{ latitude, longitude }` MapCoordinate format.
"""

import argparse
import json
from pathlib import Path

ROUTING_ROOT = Path(__file__).resolve().parent.parent


def compute_polygon_center(polygon_fc: dict) -> tuple[float, float]:
    feat = polygon_fc["features"][0] if polygon_fc.get("type") == "FeatureCollection" else polygon_fc
    ring = feat["geometry"]["coordinates"][0]
    pts = ring[:-1] if len(ring) > 1 and ring[0] == ring[-1] else ring
    return round(sum(p[1] for p in pts) / len(pts), 6), round(sum(p[0] for p in pts) / len(pts), 6)


def main():
    parser = argparse.ArgumentParser(description="Build routing/preview_map.html from SQL RPC outputs.")
    parser.add_argument("--campus-slug", type=str, default="ktu-kanuni")
    parser.add_argument("--polygon", type=Path, default=ROUTING_ROOT / "config" / "ktu_kanuni_polygon.geojson")
    parser.add_argument("--focus-buildings", type=Path, default=ROUTING_ROOT / "config" / "focus_buildings_ktu_kanuni.json")
    parser.add_argument("--out", type=Path, default=ROUTING_ROOT / "preview_map.html")
    args = parser.parse_args()

    data_dir = ROUTING_ROOT / "data" / args.campus_slug
    routes_dir = data_dir / "sample_routes"

    polygon = json.loads(args.polygon.read_text(encoding="utf-8"))
    center_lat, center_lng = compute_polygon_center(polygon)
    focus_bldgs = json.loads(args.focus_buildings.read_text(encoding="utf-8"))["focus_buildings"]
    ways = json.loads((data_dir / "ways.geojson").read_text(encoding="utf-8"))
    std_route = json.loads((routes_dir / "rektorluk_to_eembm_standart.json").read_text(encoding="utf-8"))
    acc_route = json.loads((routes_dir / "rektorluk_to_eembm_hareket_kisitli.json").read_text(encoding="utf-8"))

    slim_ways = {
        "type": "FeatureCollection",
        "features": [
            {
                "type": "Feature",
                "properties": {"highway": f["properties"].get("highway")},
                "geometry": f["geometry"],
            }
            for f in ways["features"]
        ],
    }

    html = f"""<!DOCTYPE html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Sumru — KTÜ pgRouting SQL RPC Önizleme</title>
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <style>
    * {{ box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; }}
    body {{ display: flex; height: 100vh; overflow: hidden; background: #0f172a; color: #e2e8f0; }}
    #sidebar {{ width: 400px; min-width: 320px; background: #1e293b; border-right: 1px solid #334155; display: flex; flex-direction: column; overflow: hidden; }}
    .header {{ padding: 16px 18px; border-bottom: 1px solid #334155; background: #0f172a; }}
    .header h1 {{ font-size: 16px; color: #f8fafc; margin-bottom: 4px; }}
    .header p {{ font-size: 12px; color: #94a3b8; }}
    .tabs {{ display: flex; gap: 8px; padding: 12px 16px; border-bottom: 1px solid #334155; }}
    .tab {{ flex: 1; padding: 9px 10px; border: 1px solid #475569; border-radius: 8px; background: #0f172a; color: #cbd5e1; cursor: pointer; font-size: 12px; font-weight: 600; text-align: center; }}
    .tab.active-acc {{ background: #065f46; border-color: #10b981; color: #ecfdf5; }}
    .tab.active-std {{ background: #9a3412; border-color: #f97316; color: #fff7ed; }}
    .stats {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; padding: 12px 16px; border-bottom: 1px solid #334155; }}
    .stat {{ background: #0f172a; padding: 8px 10px; border-radius: 8px; text-align: center; }}
    .stat .val {{ font-size: 15px; font-weight: 700; color: #f8fafc; }}
    .stat .lbl {{ font-size: 11px; color: #94a3b8; margin-top: 2px; }}
    .steps-title {{ padding: 10px 16px 6px; font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: .04em; color: #94a3b8; }}
    #steps-list {{ flex: 1; overflow-y: auto; padding: 6px 16px 16px; list-style: none; }}
    #steps-list li {{ padding: 9px 11px; margin-bottom: 7px; background: #0f172a; border-left: 3px solid #10b981; border-radius: 6px; font-size: 12.5px; line-height: 1.45; }}
    #steps-list li.warn {{ border-left-color: #ef4444; background: #2c1518; }}
    .legend {{ padding: 10px 16px; border-top: 1px solid #334155; font-size: 11.5px; color: #cbd5e1; display: flex; flex-wrap: wrap; gap: 10px; background: #0f172a; }}
    .dot {{ display: inline-block; width: 10px; height: 10px; border-radius: 50%; margin-right: 4px; vertical-align: middle; }}
    #map {{ flex: 1; height: 100%; }}
  </style>
</head>
<body>
  <div id="sidebar">
    <div class="header">
      <h1>Sumru — pgRouting SQL RPC Önizleme</h1>
      <p>KTU-REK → KTU-EEMBM · <code>profile: hareket_kisitli</code> (TS 9111)</p>
    </div>
    <div class="tabs">
      <button id="btn-acc" class="tab active-acc" onclick="showProfile('hareket_kisitli')">hareket_kisitli (0 Merdiven)</button>
      <button id="btn-std" class="tab" onclick="showProfile('standart')">standart (En Kısa)</button>
    </div>
    <div class="stats" id="stats"></div>
    <div class="steps-title">SQL RPC Yazılı Adım Listesi</div>
    <ul id="steps-list"></ul>
    <div class="legend">
      <span><span class="dot" style="background:#10b981"></span>hareket_kisitli</span>
      <span><span class="dot" style="background:#f97316"></span>standart</span>
      <span><span class="dot" style="background:#ef4444"></span>Merdiven</span>
      <span><span class="dot" style="background:#facc15"></span>5 Odak Bina</span>
    </div>
  </div>
  <div id="map"></div>

  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <script>
    const POLYGON = {json.dumps(polygon, ensure_ascii=False)};
    const WAYS = {json.dumps(slim_ways, ensure_ascii=False)};
    const FOCUS_BUILDINGS = {json.dumps(focus_bldgs, ensure_ascii=False)};
    const ROUTES = {{
      hareket_kisitli: {json.dumps(acc_route, ensure_ascii=False)},
      standart: {json.dumps(std_route, ensure_ascii=False)}
    }};

    const map = L.map('map').setView([{center_lat}, {center_lng}], 16);
    L.tileLayer('https://{{s}}.tile.openstreetmap.org/{{z}}/{{x}}/{{y}}.png', {{
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap contributors | Sumru pgRouting RPC'
    }}).addTo(map);

    L.geoJSON(POLYGON, {{ style: {{ color: '#60a5fa', weight: 2, dashArray: '6 4', fillOpacity: 0.04 }} }}).addTo(map);
    L.geoJSON(WAYS, {{
      style: (f) => f.properties.highway === 'steps'
        ? {{ color: '#ef4444', weight: 2.5, opacity: 0.85 }}
        : {{ color: '#64748b', weight: 1.3, opacity: 0.45 }}
    }}).addTo(map);

    FOCUS_BUILDINGS.forEach(b => {{
      const entHtml = b.entrances.map(e => `<li>${{e.label}} (${{e.is_accessible ? 'Erişilebilir' : 'Merdivenli/Ana'}})</li>`).join('');
      L.circleMarker([b.centroid.latitude, b.centroid.longitude], {{
        radius: 7, fillColor: '#facc15', color: '#0f172a', weight: 2, fillOpacity: 0.95
      }}).bindPopup(`<b>[${{b.code}}] ${{b.name}}</b><ul>${{entHtml}}</ul>`).addTo(map);
    }});

    const stdLine = L.polyline(
      ROUTES.standart.polyline.map(p => [p.latitude, p.longitude]),
      {{ color: '#f97316', weight: 5, dashArray: '8 6', opacity: 0.85 }}
    ).addTo(map);

    const accLine = L.polyline(
      ROUTES.hareket_kisitli.polyline.map(p => [p.latitude, p.longitude]),
      {{ color: '#10b981', weight: 6, opacity: 0.95 }}
    ).addTo(map);

    function showProfile(profile) {{
      const r = ROUTES[profile];
      document.getElementById('btn-acc').className = 'tab' + (profile === 'hareket_kisitli' ? ' active-acc' : '');
      document.getElementById('btn-std').className = 'tab' + (profile === 'standart' ? ' active-std' : '');
      accLine.setStyle({{ opacity: profile === 'hareket_kisitli' ? 0.95 : 0.25, weight: profile === 'hareket_kisitli' ? 6 : 3 }});
      stdLine.setStyle({{ opacity: profile === 'standart' ? 0.95 : 0.25, weight: profile === 'standart' ? 6 : 3 }});

      const sm = r.summary;
      document.getElementById('stats').innerHTML = `
        <div class="stat"><div class="val">${{sm.total_distance_m}} m</div><div class="lbl">Mesafe</div></div>
        <div class="stat"><div class="val">~${{sm.estimated_duration_min}} dk</div><div class="lbl">Tahmini Süre</div></div>
        <div class="stat"><div class="val" style="color:${{sm.steps_segments_count ? '#f87171' : '#34d399'}}">${{sm.steps_segments_count}}</div><div class="lbl">Merdiven</div></div>
      `;

      const ul = document.getElementById('steps-list');
      ul.innerHTML = '';
      r.written_steps.forEach(st => {{
        const li = document.createElement('li');
        if (st.is_steps) li.className = 'warn';
        li.textContent = `${{st.step_no}}. ${{st.instruction}}`;
        ul.appendChild(li);
      }});
    }}

    showProfile('hareket_kisitli');
    map.fitBounds(accLine.getBounds().pad(0.25));
  </script>
</body>
</html>
"""
    args.out.write_text(html, encoding="utf-8")
    print(f"Generated interactive preview (center={center_lat}, {center_lng}) -> {args.out}")


if __name__ == "__main__":
    main()
