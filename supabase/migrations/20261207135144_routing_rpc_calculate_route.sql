-- T-16 / T-67: Supabase Parametreli Rotalama RPC Fonksiyonları
-- * PostGIS ve pgRouting `extensions` şemasından çağrılır.
-- * Başlangıç ve hedef en yakın kavşağa değil, `ST_LineLocatePoint` + `ST_LineSubstring`
--   ile en yakın yaya yolu kenarına (mid-edge) bağlanır; `polyline` kullanıcının gerçek
--   konumundan başlayıp hedef konumda biter (arada boşluk bırakmaz).
-- * `pgr_dijkstra(..., directed := TRUE)` kullanılarak yokuş yukarı (`wheelchair_cost`)
--   ve yokuş aşağı (`wheelchair_reverse_cost`) asimetrik eğim maliyetleri uygulanır.
-- * Yakınlık sınırı (`max_snap_distance_m`), aynı konum toleransı ve profil yürüme hızları
--   SQL'e gömülü değildir; `routing.campus_graph_meta` üzerinden `thresholds_ts9111.json`
--   ayar dosyasından okunur.
-- * `polyline` çıktısı Cem'in `mobile/src/components/map/types.ts` MapCoordinate
--   arayüzüyle birebir uyumludur: [{ "latitude": ..., "longitude": ... }, ...].
-- * i18n uyumu: her adım yapılandırılmış alanlar (`turn`, `highway`, `highway_key`,
--   `road_name`, `distance_m`, `is_steps`, `instruction_key`, `instruction_params`) taşır;
--   `instruction` Türkçe yedek metindir.

CREATE OR REPLACE FUNCTION routing._highway_label_tr(p_hw TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE COALESCE(LOWER(p_hw), 'footway')
    WHEN 'footway'       THEN 'yaya yolu'
    WHEN 'pedestrian'    THEN 'yaya alanı'
    WHEN 'path'          THEN 'patika'
    WHEN 'steps'         THEN 'merdiven'
    WHEN 'service'       THEN 'kampüs içi yol'
    WHEN 'residential'   THEN 'kampüs içi araç yolu'
    WHEN 'living_street' THEN 'yaya öncelikli yol'
    WHEN 'unclassified'  THEN 'bağlantı yolu'
    WHEN 'tertiary'      THEN 'ana bağlantı yolu'
    WHEN 'track'         THEN 'toprak veya servis yolu'
    WHEN 'cycleway'      THEN 'bisiklet ve yaya yolu'
    ELSE 'yol'
  END;
$$;

CREATE OR REPLACE FUNCTION routing._bearing_deg(
  p1 extensions.geometry,
  p2 extensions.geometry
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
SET search_path = extensions, public, pg_temp
AS $$
  SELECT CASE
    WHEN p1 IS NULL OR p2 IS NULL OR extensions.ST_Equals(p1, p2) THEN 0.0
    ELSE MOD(
      (DEGREES(extensions.ST_Azimuth(p1::extensions.geography, p2::extensions.geography)) + 360.0)::numeric,
      360.0
    )::double precision
  END;
$$;

CREATE OR REPLACE FUNCTION routing._classify_turn(
  p_angle DOUBLE PRECISION,
  OUT turn_code TEXT,
  OUT turn_tr TEXT
)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  IF ABS(p_angle) < 25 THEN
    turn_code := 'straight';     turn_tr := 'Düz ilerleyin';
  ELSIF p_angle >= 25 AND p_angle < 60 THEN
    turn_code := 'slight_right'; turn_tr := 'Hafif sağa dönün';
  ELSIF p_angle >= 60 AND p_angle < 135 THEN
    turn_code := 'right';        turn_tr := 'Sağa dönün';
  ELSIF p_angle >= 135 THEN
    turn_code := 'sharp_right';  turn_tr := 'Keskin sağa dönün';
  ELSIF p_angle <= -25 AND p_angle > -60 THEN
    turn_code := 'slight_left';  turn_tr := 'Hafif sola dönün';
  ELSIF p_angle <= -60 AND p_angle > -135 THEN
    turn_code := 'left';         turn_tr := 'Sola dönün';
  ELSE
    turn_code := 'sharp_left';   turn_tr := 'Keskin sola dönün';
  END IF;
END;
$$;

DROP FUNCTION IF EXISTS routing._compute_route_json(UUID, TEXT, BIGINT, BIGINT, JSONB, JSONB, TEXT);

CREATE OR REPLACE FUNCTION routing._compute_route_from_edges(
  p_campus_id UUID,
  p_campus_slug TEXT,
  p_start_edge_id BIGINT,
  p_start_frac DOUBLE PRECISION,
  p_end_edge_id BIGINT,
  p_end_frac DOUBLE PRECISION,
  p_start_meta JSONB,
  p_end_meta JSONB,
  p_profile TEXT,
  p_speed_m_per_min DOUBLE PRECISION,
  p_same_tol_m DOUBLE PRECISION
)
RETURNS JSONB
LANGUAGE plpgsql
SET search_path = routing, public, extensions, pg_temp
AS $$
DECLARE
  v_se RECORD;
  v_ee RECORD;
  v_edge_sql TEXT;
  v_s_fwd DOUBLE PRECISION;
  v_s_rev DOUBLE PRECISION;
  v_e_fwd DOUBLE PRECISION;
  v_e_rev DOUBLE PRECISION;
  v_direct_cost DOUBLE PRECISION;

  v_rec RECORD;
  v_pt RECORD;
  v_raw_geom extensions.geometry;
  v_oriented extensions.geometry;
  v_seg_len DOUBLE PRECISION;
  v_seg_road_name TEXT;
  v_seg_highway TEXT;
  v_seg_is_stairs BOOLEAN;

  v_start_bearing DOUBLE PRECISION;
  v_end_bearing DOUBLE PRECISION;
  v_prev_bearing DOUBLE PRECISION := NULL;
  v_angle DOUBLE PRECISION;
  v_turn_code TEXT;
  v_turn_tr TEXT;

  v_has_grp BOOLEAN := FALSE;
  v_grp_turn_code TEXT;
  v_grp_turn_tr TEXT;
  v_grp_highway TEXT;
  v_grp_road_name TEXT;
  v_grp_is_stairs BOOLEAN;
  v_grp_dist DOUBLE PRECISION := 0.0;
  v_grp_loc JSONB;

  v_steps JSONB := '[]'::jsonb;
  v_step_no INTEGER := 0;
  v_polyline JSONB := '[]'::jsonb;
  v_last_pt JSONB := NULL;
  v_features JSONB := '[]'::jsonb;

  v_total_dist DOUBLE PRECISION := 0.0;
  v_seg_count INTEGER := 0;
  v_stairs_seg_count INTEGER := 0;
  v_start_label TEXT;
  v_end_label TEXT;
  v_road_desc TEXT;
  v_warn TEXT;
  v_instr TEXT;
  v_instr_key TEXT;
  v_instr_params JSONB;
  v_same_road BOOLEAN;
  v_user_start_pt JSONB;
  v_user_end_pt JSONB;
  v_eps CONSTANT DOUBLE PRECISION := 1e-6;
BEGIN
  IF p_profile NOT IN ('hareket_kisitli', 'standart') THEN
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023',
            DETAIL = 'route.error.invalid_profile';
  END IF;

  IF p_speed_m_per_min IS NULL OR p_speed_m_per_min <= 0 THEN
    RAISE EXCEPTION 'Profil (%) için yürüme hızı ayar dosyasında tanımlı değil veya geçersiz.', p_profile
      USING ERRCODE = '22023',
            DETAIL = 'route.error.invalid_profile';
  END IF;

  SELECT
    id, source, target, geom, length_m::double precision AS length_m,
    road_name, COALESCE(LOWER(highway), 'footway') AS highway, is_stairs,
    CASE WHEN p_profile = 'hareket_kisitli' THEN wheelchair_cost ELSE cost END AS fwd_cost,
    CASE WHEN p_profile = 'hareket_kisitli' THEN wheelchair_reverse_cost ELSE reverse_cost END AS rev_cost
  INTO v_se
  FROM routing.outdoor_edges
  WHERE id = p_start_edge_id AND campus_id = p_campus_id;

  SELECT
    id, source, target, geom, length_m::double precision AS length_m,
    road_name, COALESCE(LOWER(highway), 'footway') AS highway, is_stairs,
    CASE WHEN p_profile = 'hareket_kisitli' THEN wheelchair_cost ELSE cost END AS fwd_cost,
    CASE WHEN p_profile = 'hareket_kisitli' THEN wheelchair_reverse_cost ELSE reverse_cost END AS rev_cost
  INTO v_ee
  FROM routing.outdoor_edges
  WHERE id = p_end_edge_id AND campus_id = p_campus_id;

  IF v_se.id IS NULL OR v_ee.id IS NULL THEN
    RAISE EXCEPTION 'Başlangıç veya hedef kenarı bulunamadı.'
      USING ERRCODE = 'P0002',
            DETAIL = 'route.error.no_route';
  END IF;

  v_start_label := COALESCE(p_start_meta->>'name', 'Başlangıç noktası');
  v_end_label := COALESCE(p_end_meta->>'name', 'Hedef noktası');

  v_user_start_pt := jsonb_build_object(
    'latitude', ROUND((p_start_meta->>'latitude')::numeric, 7),
    'longitude', ROUND((p_start_meta->>'longitude')::numeric, 7)
  );
  v_user_end_pt := jsonb_build_object(
    'latitude', ROUND((p_end_meta->>'latitude')::numeric, 7),
    'longitude', ROUND((p_end_meta->>'longitude')::numeric, 7)
  );

  -- Başlangıç ve hedef aynı kenarda ve aynı konum toleransı içindeyse 0 m varış yanıtı dön
  IF v_se.id = v_ee.id AND ABS(p_end_frac - p_start_frac) * v_se.length_m <= COALESCE(p_same_tol_m, 1.0) THEN
    IF v_user_start_pt = v_user_end_pt THEN
      v_polyline := jsonb_build_array(v_user_start_pt);
    ELSE
      v_polyline := jsonb_build_array(v_user_start_pt, v_user_end_pt);
    END IF;

    v_steps := jsonb_build_array(jsonb_build_object(
      'step_no', 1,
      'turn', 'arrive',
      'instruction_key', 'route.step.already_at_destination',
      'instruction_params', jsonb_build_object('destination', v_end_label),
      'instruction', 'Zaten hedef noktasındasınız: ' || v_end_label || '.',
      'distance_m', 0.0,
      'highway', NULL,
      'highway_key', NULL,
      'road_name', NULL,
      'is_steps', FALSE,
      'location', v_user_end_pt
    ));

    RETURN jsonb_build_object(
      'campus_slug', p_campus_slug,
      'profile', p_profile,
      'voice_guidance', FALSE,
      'already_at_destination', TRUE,
      'start', p_start_meta,
      'end', p_end_meta,
      'summary', jsonb_build_object(
        'total_distance_m', 0.0,
        'estimated_duration_min', 0.0,
        'segment_count', 0,
        'written_step_count', 1,
        'steps_segments_count', 0,
        'polyline_points_count', jsonb_array_length(v_polyline)
      ),
      'written_steps', v_steps,
      'polyline', v_polyline,
      'geojson', jsonb_build_object('type', 'FeatureCollection', 'features', '[]'::jsonb)
    );
  END IF;

  -- Sanal düğüm -1 (başlangıç yolu üzerindeki izdüşüm) ve -2 (hedef yolu üzerindeki izdüşüm)
  -- Kenar bölme ile pgr_dijkstra(..., directed := TRUE) yokuş yukarı/aşağı maliyetlerini korur.
  v_s_fwd := v_se.fwd_cost;
  v_s_rev := v_se.rev_cost;
  v_e_fwd := v_ee.fwd_cost;
  v_e_rev := v_ee.rev_cost;

  IF p_profile = 'hareket_kisitli' THEN
    v_edge_sql := format(
      'SELECT id, source, target, wheelchair_cost AS cost, wheelchair_reverse_cost AS reverse_cost '
      'FROM routing.outdoor_edges WHERE campus_id = %L AND (wheelchair_cost > 0 OR wheelchair_reverse_cost > 0)',
      p_campus_id
    );
  ELSE
    v_edge_sql := format(
      'SELECT id, source, target, cost, reverse_cost '
      'FROM routing.outdoor_edges WHERE campus_id = %L',
      p_campus_id
    );
  END IF;

  -- Başlangıç kenarının sanal yarı kenarları: -101 (source -> -1) ve -102 (-1 -> target)
  v_edge_sql := v_edge_sql || format(
    ' UNION ALL SELECT -101::bigint AS id, %s::bigint AS source, -1::bigint AS target, %s::double precision AS cost, %s::double precision AS reverse_cost'
    ' UNION ALL SELECT -102::bigint AS id, -1::bigint AS source, %s::bigint AS target, %s::double precision AS cost, %s::double precision AS reverse_cost',
    v_se.source,
    CASE WHEN v_s_fwd > 0 THEN GREATEST(p_start_frac * v_s_fwd, 0.001) ELSE -1.0 END,
    CASE WHEN v_s_rev > 0 THEN GREATEST(p_start_frac * v_s_rev, 0.001) ELSE -1.0 END,
    v_se.target,
    CASE WHEN v_s_fwd > 0 THEN GREATEST((1.0 - p_start_frac) * v_s_fwd, 0.001) ELSE -1.0 END,
    CASE WHEN v_s_rev > 0 THEN GREATEST((1.0 - p_start_frac) * v_s_rev, 0.001) ELSE -1.0 END
  );

  -- Hedef kenarının sanal yarı kenarları: -201 (source -> -2) ve -202 (-2 -> target)
  v_edge_sql := v_edge_sql || format(
    ' UNION ALL SELECT -201::bigint AS id, %s::bigint AS source, -2::bigint AS target, %s::double precision AS cost, %s::double precision AS reverse_cost'
    ' UNION ALL SELECT -202::bigint AS id, -2::bigint AS source, %s::bigint AS target, %s::double precision AS cost, %s::double precision AS reverse_cost',
    v_ee.source,
    CASE WHEN v_e_fwd > 0 THEN GREATEST(p_end_frac * v_e_fwd, 0.001) ELSE -1.0 END,
    CASE WHEN v_e_rev > 0 THEN GREATEST(p_end_frac * v_e_rev, 0.001) ELSE -1.0 END,
    v_ee.target,
    CASE WHEN v_e_fwd > 0 THEN GREATEST((1.0 - p_end_frac) * v_e_fwd, 0.001) ELSE -1.0 END,
    CASE WHEN v_e_rev > 0 THEN GREATEST((1.0 - p_end_frac) * v_e_rev, 0.001) ELSE -1.0 END
  );

  -- Aynı kenar üzerinde doğrudan sanal bağlantı: -301 (-1 -> -2)
  IF v_se.id = v_ee.id THEN
    IF p_end_frac >= p_start_frac THEN
      v_direct_cost := CASE WHEN v_s_fwd > 0 THEN GREATEST((p_end_frac - p_start_frac) * v_s_fwd, 0.001) ELSE -1.0 END;
    ELSE
      v_direct_cost := CASE WHEN v_s_rev > 0 THEN GREATEST((p_start_frac - p_end_frac) * v_s_rev, 0.001) ELSE -1.0 END;
    END IF;
    v_edge_sql := v_edge_sql || format(
      ' UNION ALL SELECT -301::bigint AS id, -1::bigint AS source, -2::bigint AS target, %s::double precision AS cost, -1.0::double precision AS reverse_cost',
      v_direct_cost
    );
  END IF;

  -- Polyline kullanıcının gerçek başlangıç noktasından başlar (mobilde kopukluk olmaz)
  v_polyline := jsonb_build_array(v_user_start_pt);
  v_last_pt := v_user_start_pt;

  FOR v_rec IN
    SELECT
      r.seq,
      r.node,
      r.edge,
      e.source AS e_source,
      e.target AS e_target,
      e.road_name AS e_road_name,
      COALESCE(LOWER(e.highway), 'footway') AS e_highway,
      e.is_stairs AS e_is_stairs,
      e.length_m::double precision AS e_length_m,
      e.geom AS e_geom
    FROM extensions.pgr_dijkstra(v_edge_sql, -1::bigint, -2::bigint, directed := TRUE) r
    LEFT JOIN routing.outdoor_edges e ON e.id = r.edge AND e.campus_id = p_campus_id
    WHERE r.edge <> -1
    ORDER BY r.seq
  LOOP
    v_oriented := NULL;
    v_seg_len := 0.0;

    IF v_rec.edge = -101 THEN
      -- s1 <-> -1 (0 .. p_start_frac)
      IF p_start_frac > v_eps THEN
        v_raw_geom := extensions.ST_LineSubstring(v_se.geom, 0.0, p_start_frac);
        v_oriented := CASE WHEN v_rec.node = -1 THEN extensions.ST_Reverse(v_raw_geom) ELSE v_raw_geom END;
        v_seg_len := p_start_frac * v_se.length_m;
      END IF;
      v_seg_road_name := v_se.road_name;
      v_seg_highway := v_se.highway;
      v_seg_is_stairs := v_se.is_stairs;
    ELSIF v_rec.edge = -102 THEN
      -- -1 <-> s2 (p_start_frac .. 1)
      IF (1.0 - p_start_frac) > v_eps THEN
        v_raw_geom := extensions.ST_LineSubstring(v_se.geom, p_start_frac, 1.0);
        v_oriented := CASE WHEN v_rec.node = -1 THEN v_raw_geom ELSE extensions.ST_Reverse(v_raw_geom) END;
        v_seg_len := (1.0 - p_start_frac) * v_se.length_m;
      END IF;
      v_seg_road_name := v_se.road_name;
      v_seg_highway := v_se.highway;
      v_seg_is_stairs := v_se.is_stairs;
    ELSIF v_rec.edge = -201 THEN
      -- e1 <-> -2 (0 .. p_end_frac)
      IF p_end_frac > v_eps THEN
        v_raw_geom := extensions.ST_LineSubstring(v_ee.geom, 0.0, p_end_frac);
        v_oriented := CASE WHEN v_rec.node = -2 THEN extensions.ST_Reverse(v_raw_geom) ELSE v_raw_geom END;
        v_seg_len := p_end_frac * v_ee.length_m;
      END IF;
      v_seg_road_name := v_ee.road_name;
      v_seg_highway := v_ee.highway;
      v_seg_is_stairs := v_ee.is_stairs;
    ELSIF v_rec.edge = -202 THEN
      -- -2 <-> e2 (p_end_frac .. 1)
      IF (1.0 - p_end_frac) > v_eps THEN
        v_raw_geom := extensions.ST_LineSubstring(v_ee.geom, p_end_frac, 1.0);
        v_oriented := CASE WHEN v_rec.node = -2 THEN v_raw_geom ELSE extensions.ST_Reverse(v_raw_geom) END;
        v_seg_len := (1.0 - p_end_frac) * v_ee.length_m;
      END IF;
      v_seg_road_name := v_ee.road_name;
      v_seg_highway := v_ee.highway;
      v_seg_is_stairs := v_ee.is_stairs;
    ELSIF v_rec.edge = -301 THEN
      -- Aynı kenar üzerinde -1 -> -2
      IF ABS(p_end_frac - p_start_frac) > v_eps THEN
        v_raw_geom := extensions.ST_LineSubstring(v_se.geom, LEAST(p_start_frac, p_end_frac), GREATEST(p_start_frac, p_end_frac));
        v_oriented := CASE WHEN p_end_frac < p_start_frac THEN extensions.ST_Reverse(v_raw_geom) ELSE v_raw_geom END;
        v_seg_len := ABS(p_end_frac - p_start_frac) * v_se.length_m;
      END IF;
      v_seg_road_name := v_se.road_name;
      v_seg_highway := v_se.highway;
      v_seg_is_stairs := v_se.is_stairs;
    ELSE
      IF v_rec.node = v_rec.e_target AND v_rec.node <> v_rec.e_source THEN
        v_oriented := extensions.ST_Reverse(v_rec.e_geom);
      ELSE
        v_oriented := v_rec.e_geom;
      END IF;
      v_seg_len := v_rec.e_length_m;
      v_seg_road_name := v_rec.e_road_name;
      v_seg_highway := v_rec.e_highway;
      v_seg_is_stairs := v_rec.e_is_stairs;
    END IF;

    -- Sıfır uzunluklu sanal kenar uç noktalarını (LineString olmayanları) atla
    IF v_oriented IS NULL
       OR extensions.GeometryType(v_oriented) <> 'LINESTRING'
       OR extensions.ST_NPoints(v_oriented) < 2
       OR v_seg_len < 0.05 THEN
      CONTINUE;
    END IF;

    v_seg_count := v_seg_count + 1;
    v_total_dist := v_total_dist + v_seg_len;
    IF v_seg_is_stairs THEN
      v_stairs_seg_count := v_stairs_seg_count + 1;
    END IF;

    -- Cem'in MapCoordinate formatı: { latitude, longitude }
    FOR v_pt IN SELECT (extensions.ST_DumpPoints(v_oriented)).geom AS pt
    LOOP
      DECLARE
        v_cur_pt JSONB := jsonb_build_object(
          'latitude', ROUND(extensions.ST_Y(v_pt.pt)::numeric, 7),
          'longitude', ROUND(extensions.ST_X(v_pt.pt)::numeric, 7)
        );
      BEGIN
        IF v_last_pt IS NULL OR v_last_pt <> v_cur_pt THEN
          v_polyline := v_polyline || jsonb_build_array(v_cur_pt);
          v_last_pt := v_cur_pt;
        END IF;
      END;
    END LOOP;

    v_features := v_features || jsonb_build_array(
      jsonb_build_object(
        'type', 'Feature',
        'properties', jsonb_build_object(
          'seq', v_rec.seq,
          'edge_id', v_rec.edge,
          'name', v_seg_road_name,
          'highway', v_seg_highway,
          'is_steps', v_seg_is_stairs,
          'length_m', ROUND(v_seg_len::numeric, 2),
          'profile', p_profile
        ),
        'geometry', extensions.ST_AsGeoJSON(v_oriented)::jsonb
      )
    );

    v_start_bearing := routing._bearing_deg(
      extensions.ST_PointN(v_oriented, 1),
      extensions.ST_PointN(v_oriented, 2)
    );
    v_end_bearing := routing._bearing_deg(
      extensions.ST_PointN(v_oriented, GREATEST(extensions.ST_NPoints(v_oriented) - 1, 1)),
      extensions.ST_PointN(v_oriented, extensions.ST_NPoints(v_oriented))
    );

    IF NOT v_has_grp THEN
      v_has_grp := TRUE;
      v_grp_turn_code := 'start';
      v_grp_turn_tr := 'Başlangıç';
      v_grp_highway := v_seg_highway;
      v_grp_road_name := v_seg_road_name;
      v_grp_is_stairs := v_seg_is_stairs;
      v_grp_dist := v_seg_len;
      v_grp_loc := jsonb_build_object(
        'latitude', ROUND(extensions.ST_Y(extensions.ST_StartPoint(v_oriented))::numeric, 7),
        'longitude', ROUND(extensions.ST_X(extensions.ST_StartPoint(v_oriented))::numeric, 7)
      );
      v_prev_bearing := v_end_bearing;
    ELSE
      v_angle := MOD(((v_start_bearing - v_prev_bearing + 540.0)::numeric), 360.0)::double precision - 180.0;
      SELECT ct.turn_code, ct.turn_tr INTO v_turn_code, v_turn_tr FROM routing._classify_turn(v_angle) ct;

      v_same_road := (
        v_turn_code = 'straight'
        AND v_seg_is_stairs = v_grp_is_stairs
        AND COALESCE(v_seg_road_name, '') = COALESCE(v_grp_road_name, '')
        AND (
          v_seg_highway = v_grp_highway
          OR (NOT v_seg_is_stairs AND v_seg_len < 15.0)
        )
      );

      IF v_same_road THEN
        v_grp_dist := v_grp_dist + v_seg_len;
        v_prev_bearing := v_end_bearing;
      ELSE
        v_step_no := v_step_no + 1;
        v_road_desc := CASE
          WHEN v_grp_road_name IS NOT NULL AND v_grp_road_name <> '' THEN
            v_grp_road_name || ' (' || routing._highway_label_tr(v_grp_highway) || ')'
          ELSE routing._highway_label_tr(v_grp_highway)
        END;
        v_warn := CASE WHEN v_grp_is_stairs THEN ' Uyarı: bu bölüm merdiven içerir.' ELSE '' END;

        IF v_grp_turn_code = 'start' THEN
          v_instr_key := 'route.step.start';
          v_instr := v_start_label || ' yakınından başlayın, ' || v_road_desc || ' boyunca yaklaşık ' || ROUND(v_grp_dist)::int || ' metre ilerleyin.' || v_warn;
        ELSIF v_grp_turn_code = 'straight' THEN
          v_instr_key := 'route.step.straight';
          v_instr := UPPER(LEFT(v_road_desc, 1)) || SUBSTRING(v_road_desc FROM 2) || ' boyunca düz ' || ROUND(v_grp_dist)::int || ' metre devam edin.' || v_warn;
        ELSE
          v_instr_key := 'route.step.turn';
          v_instr := v_grp_turn_tr || ' ve ' || v_road_desc || ' boyunca ' || ROUND(v_grp_dist)::int || ' metre ilerleyin.' || v_warn;
        END IF;

        v_instr_params := jsonb_build_object(
          'start_label', CASE WHEN v_grp_turn_code = 'start' THEN p_start_meta->>'name' ELSE NULL END,
          'turn', v_grp_turn_code,
          'highway_key', v_grp_highway,
          'road_name', v_grp_road_name,
          'distance_m', ROUND(v_grp_dist::numeric, 1),
          'is_steps', v_grp_is_stairs
        );

        v_steps := v_steps || jsonb_build_array(jsonb_build_object(
          'step_no', v_step_no,
          'turn', v_grp_turn_code,
          'instruction_key', v_instr_key,
          'instruction_params', v_instr_params,
          'instruction', v_instr,
          'distance_m', ROUND(v_grp_dist::numeric, 1),
          'highway', v_grp_highway,
          'highway_key', v_grp_highway,
          'road_name', v_grp_road_name,
          'is_steps', v_grp_is_stairs,
          'location', v_grp_loc
        ));

        v_grp_turn_code := v_turn_code;
        v_grp_turn_tr := v_turn_tr;
        v_grp_highway := v_seg_highway;
        v_grp_road_name := v_seg_road_name;
        v_grp_is_stairs := v_seg_is_stairs;
        v_grp_dist := v_seg_len;
        v_grp_loc := jsonb_build_object(
          'latitude', ROUND(extensions.ST_Y(extensions.ST_StartPoint(v_oriented))::numeric, 7),
          'longitude', ROUND(extensions.ST_X(extensions.ST_StartPoint(v_oriented))::numeric, 7)
        );
        v_prev_bearing := v_end_bearing;
      END IF;
    END IF;
  END LOOP;

  -- Eğer sadece sıfır uzunluklu sanal geçişlerle aynı noktaya ulaşıldıysa (komşu uç düğümler çakıştı)
  IF v_seg_count = 0 THEN
    -- Aynı fiziksel düğümde bitişik iki farklı kenar olabilir; mesafeyi kontrol et
    IF extensions.ST_Distance(
      extensions.ST_LineInterpolatePoint(v_se.geom, p_start_frac)::extensions.geography,
      extensions.ST_LineInterpolatePoint(v_ee.geom, p_end_frac)::extensions.geography
    ) <= COALESCE(p_same_tol_m, 1.0) THEN
      IF v_user_end_pt <> v_last_pt THEN
        v_polyline := v_polyline || jsonb_build_array(v_user_end_pt);
      END IF;
      v_steps := jsonb_build_array(jsonb_build_object(
        'step_no', 1,
        'turn', 'arrive',
        'instruction_key', 'route.step.already_at_destination',
        'instruction_params', jsonb_build_object('destination', v_end_label),
        'instruction', 'Zaten hedef noktasındasınız: ' || v_end_label || '.',
        'distance_m', 0.0,
        'highway', NULL,
        'highway_key', NULL,
        'road_name', NULL,
        'is_steps', FALSE,
        'location', v_user_end_pt
      ));
      RETURN jsonb_build_object(
        'campus_slug', p_campus_slug,
        'profile', p_profile,
        'voice_guidance', FALSE,
        'already_at_destination', TRUE,
        'start', p_start_meta,
        'end', p_end_meta,
        'summary', jsonb_build_object(
          'total_distance_m', 0.0,
          'estimated_duration_min', 0.0,
          'segment_count', 0,
          'written_step_count', 1,
          'steps_segments_count', 0,
          'polyline_points_count', jsonb_array_length(v_polyline)
        ),
        'written_steps', v_steps,
        'polyline', v_polyline,
        'geojson', jsonb_build_object('type', 'FeatureCollection', 'features', '[]'::jsonb)
      );
    END IF;

    RAISE EXCEPTION 'Seçilen başlangıç ve hedef arasında "%" profili için rota bulunamadı.', p_profile
      USING ERRCODE = 'P0002',
            DETAIL = 'route.error.no_route';
  END IF;

  -- Polyline gerçek hedef noktasında biter
  IF v_last_pt IS NULL OR v_last_pt <> v_user_end_pt THEN
    v_polyline := v_polyline || jsonb_build_array(v_user_end_pt);
    v_last_pt := v_user_end_pt;
  END IF;

  IF v_has_grp THEN
    v_step_no := v_step_no + 1;
    v_road_desc := CASE
      WHEN v_grp_road_name IS NOT NULL AND v_grp_road_name <> '' THEN
        v_grp_road_name || ' (' || routing._highway_label_tr(v_grp_highway) || ')'
      ELSE routing._highway_label_tr(v_grp_highway)
    END;
    v_warn := CASE WHEN v_grp_is_stairs THEN ' Uyarı: bu bölüm merdiven içerir.' ELSE '' END;

    IF v_grp_turn_code = 'start' THEN
      v_instr_key := 'route.step.start';
      v_instr := v_start_label || ' yakınından başlayın, ' || v_road_desc || ' boyunca yaklaşık ' || ROUND(v_grp_dist)::int || ' metre ilerleyin.' || v_warn;
    ELSIF v_grp_turn_code = 'straight' THEN
      v_instr_key := 'route.step.straight';
      v_instr := UPPER(LEFT(v_road_desc, 1)) || SUBSTRING(v_road_desc FROM 2) || ' boyunca düz ' || ROUND(v_grp_dist)::int || ' metre devam edin.' || v_warn;
    ELSE
      v_instr_key := 'route.step.turn';
      v_instr := v_grp_turn_tr || ' ve ' || v_road_desc || ' boyunca ' || ROUND(v_grp_dist)::int || ' metre ilerleyin.' || v_warn;
    END IF;

    v_instr_params := jsonb_build_object(
      'start_label', CASE WHEN v_grp_turn_code = 'start' THEN p_start_meta->>'name' ELSE NULL END,
      'turn', v_grp_turn_code,
      'highway_key', v_grp_highway,
      'road_name', v_grp_road_name,
      'distance_m', ROUND(v_grp_dist::numeric, 1),
      'is_steps', v_grp_is_stairs
    );

    v_steps := v_steps || jsonb_build_array(jsonb_build_object(
      'step_no', v_step_no,
      'turn', v_grp_turn_code,
      'instruction_key', v_instr_key,
      'instruction_params', v_instr_params,
      'instruction', v_instr,
      'distance_m', ROUND(v_grp_dist::numeric, 1),
      'highway', v_grp_highway,
      'highway_key', v_grp_highway,
      'road_name', v_grp_road_name,
      'is_steps', v_grp_is_stairs,
      'location', v_grp_loc
    ));
  END IF;

  v_step_no := v_step_no + 1;
  v_steps := v_steps || jsonb_build_array(jsonb_build_object(
    'step_no', v_step_no,
    'turn', 'arrive',
    'instruction_key', 'route.step.arrive',
    'instruction_params', jsonb_build_object('destination', p_end_meta->>'name'),
    'instruction', 'Hedefe ulaştınız: ' || v_end_label || '.',
    'distance_m', 0.0,
    'highway', NULL,
    'highway_key', NULL,
    'road_name', NULL,
    'is_steps', FALSE,
    'location', v_user_end_pt
  ));

  RETURN jsonb_build_object(
    'campus_slug', p_campus_slug,
    'profile', p_profile,
    'voice_guidance', FALSE,
    'already_at_destination', FALSE,
    'start', p_start_meta,
    'end', p_end_meta,
    'summary', jsonb_build_object(
      'total_distance_m', ROUND(v_total_dist::numeric, 1),
      'estimated_duration_min', ROUND((v_total_dist / p_speed_m_per_min)::numeric, 1),
      'segment_count', v_seg_count,
      'written_step_count', v_step_no,
      'steps_segments_count', v_stairs_seg_count,
      'polyline_points_count', jsonb_array_length(v_polyline)
    ),
    'written_steps', v_steps,
    'polyline', v_polyline,
    'geojson', jsonb_build_object(
      'type', 'FeatureCollection',
      'features', v_features
    )
  );
END;
$$;

-- =============================================================================
-- PUBLIC RPC 1: Koordinattan Koordinata Rota Hesaplama (Mid-Edge Snap + Mobil Ana RPC)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.calculate_route(
  p_campus_slug TEXT,
  p_start_lat DOUBLE PRECISION,
  p_start_lng DOUBLE PRECISION,
  p_end_lat DOUBLE PRECISION,
  p_end_lng DOUBLE PRECISION,
  p_profile TEXT DEFAULT 'hareket_kisitli'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = routing, public, extensions, pg_temp
AS $$
DECLARE
  v_campus_id UUID;
  v_campus_boundary extensions.geometry;
  v_main_raw BIGINT;
  v_main_wc BIGINT;
  v_max_snap_m DOUBLE PRECISION;
  v_same_tol_m DOUBLE PRECISION;
  v_speed_m_per_min DOUBLE PRECISION;
  v_start_geom extensions.geometry;
  v_end_geom extensions.geometry;
  v_se RECORD;
  v_ee RECORD;
  v_start_snap_m DOUBLE PRECISION;
  v_end_snap_m DOUBLE PRECISION;
BEGIN
  IF p_profile IS NULL OR p_profile NOT IN ('hareket_kisitli', 'standart') THEN
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023',
            DETAIL = 'route.error.invalid_profile',
            HINT = 'Merdivensiz engelli rotası için p_profile = ''hareket_kisitli'' gönderin.';
  END IF;

  IF p_start_lat IS NULL OR p_start_lng IS NULL OR p_end_lat IS NULL OR p_end_lng IS NULL
     OR p_start_lat = 'NaN'::double precision OR p_start_lng = 'NaN'::double precision
     OR p_end_lat   = 'NaN'::double precision OR p_end_lng   = 'NaN'::double precision
     OR p_start_lat NOT BETWEEN -90.0 AND 90.0 OR p_end_lat NOT BETWEEN -90.0 AND 90.0
     OR p_start_lng NOT BETWEEN -180.0 AND 180.0 OR p_end_lng NOT BETWEEN -180.0 AND 180.0 THEN
    RAISE EXCEPTION 'Başlangıç ve bitiş koordinatları boş veya geçersiz aralıkta.'
      USING ERRCODE = '22023',
            DETAIL = 'route.error.invalid_coordinates';
  END IF;

  SELECT
    c.id,
    c.boundary,
    m.main_raw_component_id,
    m.main_wheelchair_component_id,
    m.max_snap_distance_m,
    m.same_location_tolerance_m,
    (m.profile_speeds_m_per_min ->> p_profile)::double precision
  INTO
    v_campus_id,
    v_campus_boundary,
    v_main_raw,
    v_main_wc,
    v_max_snap_m,
    v_same_tol_m,
    v_speed_m_per_min
  FROM public.campuses c
  JOIN routing.campus_graph_meta m ON m.campus_id = c.id
  WHERE c.slug = p_campus_slug;

  IF v_campus_id IS NULL THEN
    RAISE EXCEPTION 'Kampüs bulunamadı veya rota grafı yüklenmemiş: "%".', COALESCE(p_campus_slug, 'NULL')
      USING ERRCODE = '22023',
            DETAIL = 'route.error.campus_not_found';
  END IF;

  v_start_geom := extensions.ST_SetSRID(extensions.ST_MakePoint(p_start_lng, p_start_lat), 4326);
  v_end_geom := extensions.ST_SetSRID(extensions.ST_MakePoint(p_end_lng, p_end_lat), 4326);

  IF NOT extensions.ST_Covers(v_campus_boundary, v_start_geom) THEN
    RAISE EXCEPTION 'Başlangıç konumu (%, %) "%" kampüs sınırları dışında.', p_start_lat, p_start_lng, p_campus_slug
      USING ERRCODE = '22023',
            DETAIL = 'route.error.out_of_campus';
  END IF;

  IF NOT extensions.ST_Covers(v_campus_boundary, v_end_geom) THEN
    RAISE EXCEPTION 'Hedef konumu (%, %) "%" kampüs sınırları dışında.', p_end_lat, p_end_lng, p_campus_slug
      USING ERRCODE = '22023',
            DETAIL = 'route.error.out_of_campus';
  END IF;

  -- En yakın kavşağa değil, en yakın yaya yolu kenarına (mid-edge) bağlan
  IF p_profile = 'hareket_kisitli' THEN
    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_start_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_start_geom)) AS proj_pt
    INTO v_se
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND (e.wheelchair_cost > 0 OR e.wheelchair_reverse_cost > 0)
      AND ns.wheelchair_component_id = v_main_wc
      AND nt.wheelchair_component_id = v_main_wc
    ORDER BY e.geom <-> v_start_geom
    LIMIT 1;

    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_end_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_end_geom)) AS proj_pt
    INTO v_ee
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND (e.wheelchair_cost > 0 OR e.wheelchair_reverse_cost > 0)
      AND ns.wheelchair_component_id = v_main_wc
      AND nt.wheelchair_component_id = v_main_wc
    ORDER BY e.geom <-> v_end_geom
    LIMIT 1;
  ELSE
    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_start_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_start_geom)) AS proj_pt
    INTO v_se
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND ns.raw_component_id = v_main_raw
      AND nt.raw_component_id = v_main_raw
    ORDER BY e.geom <-> v_start_geom
    LIMIT 1;

    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_end_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_end_geom)) AS proj_pt
    INTO v_ee
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND ns.raw_component_id = v_main_raw
      AND nt.raw_component_id = v_main_raw
    ORDER BY e.geom <-> v_end_geom
    LIMIT 1;
  END IF;

  v_start_snap_m := CASE WHEN v_se.id IS NOT NULL THEN extensions.ST_Distance(v_start_geom::extensions.geography, v_se.proj_pt::extensions.geography) ELSE NULL END;
  v_end_snap_m   := CASE WHEN v_ee.id IS NOT NULL THEN extensions.ST_Distance(v_end_geom::extensions.geography, v_ee.proj_pt::extensions.geography) ELSE NULL END;

  IF v_se.id IS NULL OR v_start_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Başlangıç konumu en yakın yaya yoluna çok uzak (% m; sınır: % m).',
      ROUND(COALESCE(v_start_snap_m, -1)::numeric, 1), v_max_snap_m
      USING ERRCODE = '22023',
            DETAIL = 'route.error.too_far_from_path';
  END IF;

  IF v_ee.id IS NULL OR v_end_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Hedef konumu en yakın yaya yoluna çok uzak (% m; sınır: % m).',
      ROUND(COALESCE(v_end_snap_m, -1)::numeric, 1), v_max_snap_m
      USING ERRCODE = '22023',
            DETAIL = 'route.error.too_far_from_path';
  END IF;

  RETURN routing._compute_route_from_edges(
    v_campus_id,
    p_campus_slug,
    v_se.id,
    v_se.frac,
    v_ee.id,
    v_ee.frac,
    jsonb_build_object(
      'latitude', p_start_lat,
      'longitude', p_start_lng,
      'edge_id', v_se.id,
      'edge_fraction', ROUND(v_se.frac::numeric, 5),
      'snap_distance_m', ROUND(v_start_snap_m::numeric, 1),
      'snapped_point', jsonb_build_object(
        'latitude', ROUND(extensions.ST_Y(v_se.proj_pt)::numeric, 7),
        'longitude', ROUND(extensions.ST_X(v_se.proj_pt)::numeric, 7)
      )
    ),
    jsonb_build_object(
      'latitude', p_end_lat,
      'longitude', p_end_lng,
      'edge_id', v_ee.id,
      'edge_fraction', ROUND(v_ee.frac::numeric, 5),
      'snap_distance_m', ROUND(v_end_snap_m::numeric, 1),
      'snapped_point', jsonb_build_object(
        'latitude', ROUND(extensions.ST_Y(v_ee.proj_pt)::numeric, 7),
        'longitude', ROUND(extensions.ST_X(v_ee.proj_pt)::numeric, 7)
      )
    ),
    p_profile,
    v_speed_m_per_min,
    v_same_tol_m
  );
END;
$$;

-- =============================================================================
-- PUBLIC RPC 2: Bina Kodundan Bina Koduna Rota (public.buildings + building_entrances)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.calculate_route_between_buildings(
  p_campus_slug TEXT,
  p_start_building_code TEXT,
  p_end_building_code TEXT,
  p_profile TEXT DEFAULT 'hareket_kisitli'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = routing, public, extensions, pg_temp
AS $$
DECLARE
  v_campus_id UUID;
  v_campus_boundary extensions.geometry;
  v_main_raw BIGINT;
  v_main_wc BIGINT;
  v_max_snap_m DOUBLE PRECISION;
  v_same_tol_m DOUBLE PRECISION;
  v_speed_m_per_min DOUBLE PRECISION;
  v_sb RECORD;
  v_eb RECORD;
  v_start_geom extensions.geometry;
  v_end_geom extensions.geometry;
  v_se RECORD;
  v_ee RECORD;
  v_start_snap_m DOUBLE PRECISION;
  v_end_snap_m DOUBLE PRECISION;
BEGIN
  IF p_profile IS NULL OR p_profile NOT IN ('hareket_kisitli', 'standart') THEN
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023',
            DETAIL = 'route.error.invalid_profile';
  END IF;

  SELECT
    c.id,
    c.boundary,
    m.main_raw_component_id,
    m.main_wheelchair_component_id,
    m.max_snap_distance_m,
    m.same_location_tolerance_m,
    (m.profile_speeds_m_per_min ->> p_profile)::double precision
  INTO
    v_campus_id,
    v_campus_boundary,
    v_main_raw,
    v_main_wc,
    v_max_snap_m,
    v_same_tol_m,
    v_speed_m_per_min
  FROM public.campuses c
  JOIN routing.campus_graph_meta m ON m.campus_id = c.id
  WHERE c.slug = p_campus_slug;

  IF v_campus_id IS NULL THEN
    RAISE EXCEPTION 'Kampüs bulunamadı veya rota grafı yüklenmemiş: "%".', COALESCE(p_campus_slug, 'NULL')
      USING ERRCODE = '22023',
            DETAIL = 'route.error.campus_not_found';
  END IF;

  SELECT b.id, b.code, b.name, b.centroid
  INTO v_sb
  FROM public.buildings b
  WHERE b.campus_id = v_campus_id AND b.code = p_start_building_code;

  SELECT b.id, b.code, b.name, b.centroid
  INTO v_eb
  FROM public.buildings b
  WHERE b.campus_id = v_campus_id AND b.code = p_end_building_code;

  IF v_sb.id IS NULL OR v_eb.id IS NULL THEN
    RAISE EXCEPTION 'Başlangıç (%) veya hedef (%) bina kodu bulunamadı.', p_start_building_code, p_end_building_code
      USING ERRCODE = 'P0002',
            DETAIL = 'route.error.building_not_found';
  END IF;

  -- hareket_kisitli için erişilebilir girişi, standart için ana girişi tercih et
  SELECT location INTO v_start_geom
  FROM public.building_entrances
  WHERE building_id = v_sb.id
  ORDER BY
    CASE WHEN p_profile = 'hareket_kisitli' THEN is_accessible ELSE is_main END DESC,
    is_main DESC
  LIMIT 1;
  v_start_geom := COALESCE(v_start_geom, v_sb.centroid);

  SELECT location INTO v_end_geom
  FROM public.building_entrances
  WHERE building_id = v_eb.id
  ORDER BY
    CASE WHEN p_profile = 'hareket_kisitli' THEN is_accessible ELSE is_main END DESC,
    is_main DESC
  LIMIT 1;
  v_end_geom := COALESCE(v_end_geom, v_eb.centroid);

  IF NOT extensions.ST_Covers(v_campus_boundary, v_start_geom)
     OR NOT extensions.ST_Covers(v_campus_boundary, v_end_geom) THEN
    RAISE EXCEPTION 'Seçilen binalardan biri "%" kampüs sınırları dışında.', p_campus_slug
      USING ERRCODE = '22023',
            DETAIL = 'route.error.out_of_campus';
  END IF;

  IF p_profile = 'hareket_kisitli' THEN
    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_start_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_start_geom)) AS proj_pt
    INTO v_se
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND (e.wheelchair_cost > 0 OR e.wheelchair_reverse_cost > 0)
      AND ns.wheelchair_component_id = v_main_wc
      AND nt.wheelchair_component_id = v_main_wc
    ORDER BY e.geom <-> v_start_geom
    LIMIT 1;

    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_end_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_end_geom)) AS proj_pt
    INTO v_ee
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND (e.wheelchair_cost > 0 OR e.wheelchair_reverse_cost > 0)
      AND ns.wheelchair_component_id = v_main_wc
      AND nt.wheelchair_component_id = v_main_wc
    ORDER BY e.geom <-> v_end_geom
    LIMIT 1;
  ELSE
    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_start_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_start_geom)) AS proj_pt
    INTO v_se
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND ns.raw_component_id = v_main_raw
      AND nt.raw_component_id = v_main_raw
    ORDER BY e.geom <-> v_start_geom
    LIMIT 1;

    SELECT
      e.id,
      extensions.ST_LineLocatePoint(e.geom, v_end_geom) AS frac,
      extensions.ST_LineInterpolatePoint(e.geom, extensions.ST_LineLocatePoint(e.geom, v_end_geom)) AS proj_pt
    INTO v_ee
    FROM routing.outdoor_edges e
    JOIN routing.outdoor_nodes ns ON ns.id = e.source
    JOIN routing.outdoor_nodes nt ON nt.id = e.target
    WHERE e.campus_id = v_campus_id
      AND ns.raw_component_id = v_main_raw
      AND nt.raw_component_id = v_main_raw
    ORDER BY e.geom <-> v_end_geom
    LIMIT 1;
  END IF;

  v_start_snap_m := CASE WHEN v_se.id IS NOT NULL THEN extensions.ST_Distance(v_start_geom::extensions.geography, v_se.proj_pt::extensions.geography) ELSE NULL END;
  v_end_snap_m   := CASE WHEN v_ee.id IS NOT NULL THEN extensions.ST_Distance(v_end_geom::extensions.geography, v_ee.proj_pt::extensions.geography) ELSE NULL END;

  IF v_se.id IS NULL OR v_start_snap_m > v_max_snap_m
     OR v_ee.id IS NULL OR v_end_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Bina girişi en yakın yaya yoluna çok uzak (sınır: % m).', v_max_snap_m
      USING ERRCODE = '22023',
            DETAIL = 'route.error.too_far_from_path';
  END IF;

  RETURN routing._compute_route_from_edges(
    v_campus_id,
    p_campus_slug,
    v_se.id,
    v_se.frac,
    v_ee.id,
    v_ee.frac,
    jsonb_build_object(
      'building_id', v_sb.id, 'code', v_sb.code, 'name', v_sb.name,
      'latitude', ROUND(extensions.ST_Y(v_start_geom)::numeric, 7),
      'longitude', ROUND(extensions.ST_X(v_start_geom)::numeric, 7),
      'edge_id', v_se.id,
      'edge_fraction', ROUND(v_se.frac::numeric, 5),
      'snap_distance_m', ROUND(v_start_snap_m::numeric, 1),
      'snapped_point', jsonb_build_object(
        'latitude', ROUND(extensions.ST_Y(v_se.proj_pt)::numeric, 7),
        'longitude', ROUND(extensions.ST_X(v_se.proj_pt)::numeric, 7)
      )
    ),
    jsonb_build_object(
      'building_id', v_eb.id, 'code', v_eb.code, 'name', v_eb.name,
      'latitude', ROUND(extensions.ST_Y(v_end_geom)::numeric, 7),
      'longitude', ROUND(extensions.ST_X(v_end_geom)::numeric, 7),
      'edge_id', v_ee.id,
      'edge_fraction', ROUND(v_ee.frac::numeric, 5),
      'snap_distance_m', ROUND(v_end_snap_m::numeric, 1),
      'snapped_point', jsonb_build_object(
        'latitude', ROUND(extensions.ST_Y(v_ee.proj_pt)::numeric, 7),
        'longitude', ROUND(extensions.ST_X(v_ee.proj_pt)::numeric, 7)
      )
    ),
    p_profile,
    v_speed_m_per_min,
    v_same_tol_m
  );
END;
$$;

REVOKE ALL ON FUNCTION public.calculate_route(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calculate_route(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.calculate_route_between_buildings(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calculate_route_between_buildings(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
