-- T-16 / T-67: Supabase Parametreli Rotalama RPC Fonksiyonları
-- * PostGIS ve pgRouting `extensions` şemasından çağrılır.
-- * `polyline` çıktısı Cem'in `mobile/src/components/map/types.ts` MapCoordinate
--   arayüzüyle birebir uyumludur: [{ "latitude": ..., "longitude": ... }, ...].
-- * `p_profile` parametrelidir: 'hareket_kisitli' (varsayılan) ve 'standart' (H1 ham rota).
--   Desteklenmeyen diğer profiller (ör. 'gorme_engelli') için açık SQLSTATE 22023 hatası döner.
-- * Koordinat doğrulaması: NULL/NaN/aralık dışı koordinatlar, `public.campuses.boundary`
--   dışındaki noktalar ve en yakın graf düğümüne > 100 m uzak noktalar SQLSTATE 22023 döner.
-- * Başlangıç ve hedef aynı düğüme düşerse hata yerine 0 m varış yanıtı döner.
-- * i18n uyumu: her adım yapılandırılmış alanlar (`turn`, `highway`, `road_name`, `distance_m`,
--   `is_steps`, `instruction_key`, `instruction_params`) taşır; `instruction` Türkçe yedek metindir.
-- * Tüm dinamik sorgular doğrulanmış UUID ile PostgreSQL `format(%L)` üzerinden kurulur.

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

CREATE OR REPLACE FUNCTION routing._compute_route_json(
  p_campus_id UUID,
  p_campus_slug TEXT,
  p_start_node BIGINT,
  p_end_node BIGINT,
  p_start_meta JSONB,
  p_end_meta JSONB,
  p_profile TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SET search_path = routing, public, extensions, pg_temp
AS $$
DECLARE
  v_edge_sql TEXT;
  v_rec RECORD;
  v_pt RECORD;
  v_oriented extensions.geometry;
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
  v_speed_m_per_min DOUBLE PRECISION;
  v_start_label TEXT;
  v_end_label TEXT;
  v_road_desc TEXT;
  v_warn TEXT;
  v_instr TEXT;
  v_instr_key TEXT;
  v_instr_params JSONB;
  v_same_road BOOLEAN;
  v_same_start_pt JSONB;
  v_same_end_pt JSONB;
BEGIN
  IF p_profile = 'hareket_kisitli' THEN
    v_edge_sql := format(
      'SELECT id, source, target, wheelchair_cost AS cost, wheelchair_reverse_cost AS reverse_cost '
      'FROM routing.outdoor_edges WHERE campus_id = %L AND wheelchair_cost > 0',
      p_campus_id
    );
    v_speed_m_per_min := 50.0;
  ELSIF p_profile = 'standart' THEN
    v_edge_sql := format(
      'SELECT id, source, target, cost, reverse_cost '
      'FROM routing.outdoor_edges WHERE campus_id = %L',
      p_campus_id
    );
    v_speed_m_per_min := 75.0;
  ELSE
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023';
  END IF;

  v_start_label := COALESCE(p_start_meta->>'name', 'Başlangıç noktası');
  v_end_label := COALESCE(p_end_meta->>'name', 'Hedef noktası');

  -- Başlangıç ve hedef aynı graf düğümüne düşerse 0 metrelik temiz varış yanıtı dön
  IF p_start_node = p_end_node THEN
    v_same_start_pt := jsonb_build_object(
      'latitude', (p_start_meta->>'latitude')::numeric,
      'longitude', (p_start_meta->>'longitude')::numeric
    );
    v_same_end_pt := jsonb_build_object(
      'latitude', (p_end_meta->>'latitude')::numeric,
      'longitude', (p_end_meta->>'longitude')::numeric
    );
    IF v_same_start_pt = v_same_end_pt THEN
      v_polyline := jsonb_build_array(v_same_start_pt);
    ELSE
      v_polyline := jsonb_build_array(v_same_start_pt, v_same_end_pt);
    END IF;

    v_steps := jsonb_build_array(jsonb_build_object(
      'step_no', 1,
      'turn', 'arrive',
      'instruction_key', 'route.step.already_at_destination',
      'instruction_params', jsonb_build_object(
        'destination', v_end_label
      ),
      'instruction', 'Zaten hedef noktasındasınız: ' || v_end_label || '.',
      'distance_m', 0.0,
      'highway', NULL,
      'highway_key', NULL,
      'road_name', NULL,
      'is_steps', FALSE,
      'location', v_same_end_pt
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
      'geojson', jsonb_build_object(
        'type', 'FeatureCollection',
        'features', '[]'::jsonb
      )
    );
  END IF;

  FOR v_rec IN
    SELECT
      r.seq,
      r.node,
      r.edge,
      e.source,
      e.target,
      e.road_name,
      COALESCE(LOWER(e.highway), 'footway') AS highway,
      e.is_stairs,
      e.length_m::double precision AS length_m,
      e.geom
    FROM extensions.pgr_dijkstra(v_edge_sql, p_start_node, p_end_node, directed := FALSE) r
    JOIN routing.outdoor_edges e ON e.id = r.edge AND e.campus_id = p_campus_id
    ORDER BY r.seq
  LOOP
    v_seg_count := v_seg_count + 1;
    v_total_dist := v_total_dist + v_rec.length_m;
    IF v_rec.is_stairs THEN
      v_stairs_seg_count := v_stairs_seg_count + 1;
    END IF;

    IF v_rec.node = v_rec.target AND v_rec.node <> v_rec.source THEN
      v_oriented := extensions.ST_Reverse(v_rec.geom);
    ELSE
      v_oriented := v_rec.geom;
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
          'name', v_rec.road_name,
          'highway', v_rec.highway,
          'is_steps', v_rec.is_stairs,
          'length_m', ROUND(v_rec.length_m::numeric, 2),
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
      v_grp_highway := v_rec.highway;
      v_grp_road_name := v_rec.road_name;
      v_grp_is_stairs := v_rec.is_stairs;
      v_grp_dist := v_rec.length_m;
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
        AND v_rec.is_stairs = v_grp_is_stairs
        AND COALESCE(v_rec.road_name, '') = COALESCE(v_grp_road_name, '')
        AND (v_rec.highway = v_grp_highway OR NOT v_rec.is_stairs)
      );

      IF v_same_road THEN
        v_grp_dist := v_grp_dist + v_rec.length_m;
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
        v_grp_highway := v_rec.highway;
        v_grp_road_name := v_rec.road_name;
        v_grp_is_stairs := v_rec.is_stairs;
        v_grp_dist := v_rec.length_m;
        v_grp_loc := jsonb_build_object(
          'latitude', ROUND(extensions.ST_Y(extensions.ST_StartPoint(v_oriented))::numeric, 7),
          'longitude', ROUND(extensions.ST_X(extensions.ST_StartPoint(v_oriented))::numeric, 7)
        );
        v_prev_bearing := v_end_bearing;
      END IF;
    END IF;
  END LOOP;

  IF v_seg_count = 0 THEN
    RAISE EXCEPTION 'Seçilen başlangıç ve hedef arasında "%" profili için rota bulunamadı.', p_profile
      USING ERRCODE = 'P0002';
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
    'instruction_params', jsonb_build_object(
      'destination', p_end_meta->>'name'
    ),
    'instruction', 'Hedefe ulaştınız: ' || v_end_label || '.',
    'distance_m', 0.0,
    'highway', NULL,
    'highway_key', NULL,
    'road_name', NULL,
    'is_steps', FALSE,
    'location', v_last_pt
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
      'estimated_duration_min', ROUND((v_total_dist / v_speed_m_per_min)::numeric, 1),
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
-- PUBLIC RPC 1: Koordinattan Koordinata Rota Hesaplama (Mobil Ana RPC)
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
  v_max_snap_m CONSTANT DOUBLE PRECISION := 100.0;
  v_campus_id UUID;
  v_campus_boundary extensions.geometry;
  v_main_raw BIGINT;
  v_main_wc BIGINT;
  v_start_geom extensions.geometry;
  v_end_geom extensions.geometry;
  v_start_node BIGINT;
  v_end_node BIGINT;
  v_start_snap_m DOUBLE PRECISION;
  v_end_snap_m DOUBLE PRECISION;
BEGIN
  IF p_profile IS NULL OR p_profile NOT IN ('hareket_kisitli', 'standart') THEN
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023',
            HINT = 'Merdivensiz engelli rotası için p_profile = ''hareket_kisitli'' gönderin.';
  END IF;

  IF p_start_lat IS NULL OR p_start_lng IS NULL OR p_end_lat IS NULL OR p_end_lng IS NULL
     OR p_start_lat = 'NaN'::double precision OR p_start_lng = 'NaN'::double precision
     OR p_end_lat   = 'NaN'::double precision OR p_end_lng   = 'NaN'::double precision
     OR p_start_lat NOT BETWEEN -90.0 AND 90.0 OR p_end_lat NOT BETWEEN -90.0 AND 90.0
     OR p_start_lng NOT BETWEEN -180.0 AND 180.0 OR p_end_lng NOT BETWEEN -180.0 AND 180.0 THEN
    RAISE EXCEPTION 'Başlangıç ve bitiş koordinatları boş veya geçersiz aralıkta.'
      USING ERRCODE = '22023';
  END IF;

  SELECT c.id, c.boundary, m.main_raw_component_id, m.main_wheelchair_component_id
  INTO v_campus_id, v_campus_boundary, v_main_raw, v_main_wc
  FROM public.campuses c
  JOIN routing.campus_graph_meta m ON m.campus_id = c.id
  WHERE c.slug = p_campus_slug;

  IF v_campus_id IS NULL THEN
    RAISE EXCEPTION 'Kampüs bulunamadı veya rota grafı yüklenmemiş: "%".', COALESCE(p_campus_slug, 'NULL')
      USING ERRCODE = '22023';
  END IF;

  v_start_geom := extensions.ST_SetSRID(extensions.ST_MakePoint(p_start_lng, p_start_lat), 4326);
  v_end_geom := extensions.ST_SetSRID(extensions.ST_MakePoint(p_end_lng, p_end_lat), 4326);

  IF NOT extensions.ST_Covers(v_campus_boundary, v_start_geom) THEN
    RAISE EXCEPTION 'Başlangıç konumu (%, %) "%" kampüs sınırları dışında.', p_start_lat, p_start_lng, p_campus_slug
      USING ERRCODE = '22023';
  END IF;

  IF NOT extensions.ST_Covers(v_campus_boundary, v_end_geom) THEN
    RAISE EXCEPTION 'Hedef konumu (%, %) "%" kampüs sınırları dışında.', p_end_lat, p_end_lng, p_campus_slug
      USING ERRCODE = '22023';
  END IF;

  IF p_profile = 'hareket_kisitli' THEN
    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_start_geom::extensions.geography)
    INTO v_start_node, v_start_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND wheelchair_component_id = v_main_wc
    ORDER BY geom <-> v_start_geom LIMIT 1;

    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_end_geom::extensions.geography)
    INTO v_end_node, v_end_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND wheelchair_component_id = v_main_wc
    ORDER BY geom <-> v_end_geom LIMIT 1;
  ELSE
    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_start_geom::extensions.geography)
    INTO v_start_node, v_start_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND raw_component_id = v_main_raw
    ORDER BY geom <-> v_start_geom LIMIT 1;

    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_end_geom::extensions.geography)
    INTO v_end_node, v_end_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND raw_component_id = v_main_raw
    ORDER BY geom <-> v_end_geom LIMIT 1;
  END IF;

  IF v_start_node IS NULL OR v_start_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Başlangıç konumu en yakın yaya ağı düğümüne çok uzak (% m; sınır: % m).',
      ROUND(COALESCE(v_start_snap_m, -1)::numeric, 1), v_max_snap_m
      USING ERRCODE = '22023';
  END IF;

  IF v_end_node IS NULL OR v_end_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Hedef konumu en yakın yaya ağı düğümüne çok uzak (% m; sınır: % m).',
      ROUND(COALESCE(v_end_snap_m, -1)::numeric, 1), v_max_snap_m
      USING ERRCODE = '22023';
  END IF;

  RETURN routing._compute_route_json(
    v_campus_id,
    p_campus_slug,
    v_start_node,
    v_end_node,
    jsonb_build_object(
      'latitude', p_start_lat,
      'longitude', p_start_lng,
      'node_id', v_start_node,
      'snap_distance_m', ROUND(v_start_snap_m::numeric, 1)
    ),
    jsonb_build_object(
      'latitude', p_end_lat,
      'longitude', p_end_lng,
      'node_id', v_end_node,
      'snap_distance_m', ROUND(v_end_snap_m::numeric, 1)
    ),
    p_profile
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
  v_max_snap_m CONSTANT DOUBLE PRECISION := 100.0;
  v_campus_id UUID;
  v_campus_boundary extensions.geometry;
  v_main_raw BIGINT;
  v_main_wc BIGINT;
  v_sb RECORD;
  v_eb RECORD;
  v_start_geom extensions.geometry;
  v_end_geom extensions.geometry;
  v_start_node BIGINT;
  v_end_node BIGINT;
  v_start_snap_m DOUBLE PRECISION;
  v_end_snap_m DOUBLE PRECISION;
BEGIN
  IF p_profile IS NULL OR p_profile NOT IN ('hareket_kisitli', 'standart') THEN
    RAISE EXCEPTION 'Desteklenmeyen profil: "%". Şu an desteklenen profiller: hareket_kisitli, standart.', COALESCE(p_profile, 'NULL')
      USING ERRCODE = '22023';
  END IF;

  SELECT c.id, c.boundary, m.main_raw_component_id, m.main_wheelchair_component_id
  INTO v_campus_id, v_campus_boundary, v_main_raw, v_main_wc
  FROM public.campuses c
  JOIN routing.campus_graph_meta m ON m.campus_id = c.id
  WHERE c.slug = p_campus_slug;

  IF v_campus_id IS NULL THEN
    RAISE EXCEPTION 'Kampüs bulunamadı veya rota grafı yüklenmemiş: "%".', COALESCE(p_campus_slug, 'NULL')
      USING ERRCODE = '22023';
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
      USING ERRCODE = 'P0002';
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
      USING ERRCODE = '22023';
  END IF;

  IF p_profile = 'hareket_kisitli' THEN
    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_start_geom::extensions.geography)
    INTO v_start_node, v_start_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND wheelchair_component_id = v_main_wc
    ORDER BY geom <-> v_start_geom LIMIT 1;

    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_end_geom::extensions.geography)
    INTO v_end_node, v_end_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND wheelchair_component_id = v_main_wc
    ORDER BY geom <-> v_end_geom LIMIT 1;
  ELSE
    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_start_geom::extensions.geography)
    INTO v_start_node, v_start_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND raw_component_id = v_main_raw
    ORDER BY geom <-> v_start_geom LIMIT 1;

    SELECT id, extensions.ST_Distance(geom::extensions.geography, v_end_geom::extensions.geography)
    INTO v_end_node, v_end_snap_m
    FROM routing.outdoor_nodes
    WHERE campus_id = v_campus_id AND raw_component_id = v_main_raw
    ORDER BY geom <-> v_end_geom LIMIT 1;
  END IF;

  IF v_start_node IS NULL OR v_start_snap_m > v_max_snap_m
     OR v_end_node IS NULL OR v_end_snap_m > v_max_snap_m THEN
    RAISE EXCEPTION 'Bina girişi en yakın yaya ağı düğümüne çok uzak (sınır: % m).', v_max_snap_m
      USING ERRCODE = '22023';
  END IF;

  RETURN routing._compute_route_json(
    v_campus_id,
    p_campus_slug,
    v_start_node,
    v_end_node,
    jsonb_build_object(
      'building_id', v_sb.id, 'code', v_sb.code, 'name', v_sb.name,
      'latitude', ROUND(extensions.ST_Y(v_start_geom)::numeric, 7),
      'longitude', ROUND(extensions.ST_X(v_start_geom)::numeric, 7),
      'node_id', v_start_node,
      'snap_distance_m', ROUND(v_start_snap_m::numeric, 1)
    ),
    jsonb_build_object(
      'building_id', v_eb.id, 'code', v_eb.code, 'name', v_eb.name,
      'latitude', ROUND(extensions.ST_Y(v_end_geom)::numeric, 7),
      'longitude', ROUND(extensions.ST_X(v_end_geom)::numeric, 7),
      'node_id', v_end_node,
      'snap_distance_m', ROUND(v_end_snap_m::numeric, 1)
    ),
    p_profile
  );
END;
$$;

REVOKE ALL ON FUNCTION public.calculate_route(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calculate_route(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.calculate_route_between_buildings(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.calculate_route_between_buildings(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
