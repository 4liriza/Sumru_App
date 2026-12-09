-- T-16: Tamamen bağımsız (deterministik fixture), CI-uyumlu rotalama SQL test paketi
-- * Canlı OSM verisine veya kırılgan mesafe aralıklarına bağımlı değildir; kendi sentetik
--   test kampüsünü (`test-routing-fixture`) işlem içinde kurar ve ROLLBACK ile geri alır.
-- * plpgsql.check_asserts = off durumunda dahi sessizce atlanmaması için ASSERT kullanılmaz;
--   tüm kontroller açık IF NOT (...) THEN RAISE EXCEPTION 'FAIL ...'; END IF; biçimindedir.
-- * Test edilenler:
--   0) seed.sql KTÜ 13 noktalı poligon + 5 odak bina + 10 giriş
--   1) anon rolü + RLS izolasyonu (routing.* doğrudan okunamaz)
--   2) Merdiven dışlama + asimetrik eğim yönü (yukarı != aşağı) + ayar tabanlı hız + i18n
--   3) Farklı yol türlerinin (footway -> residential) düz devam edilse bile birleşmemesi
--   4) Kenar ortası bağlanma (mid-edge snap) + gerçek konumdan başlayan polyline
--   5) Makine okunur PG_EXCEPTION_DETAIL hata anahtarları (route.error.*)
--   6) Aynı konum / aynı bina -> 0 m varış yanıtı (already_at_destination = true)
--   7) İsteğe bağlı canlı KTÜ yapısal duman testi
--
-- Çalıştırma: psql -v ON_ERROR_STOP=1 -f supabase/tests/routing_rpc.test.sql

BEGIN;

-- =============================================================================
-- 0. seed.sql doğrulaması (KTÜ 13 noktalı poligon + 5 odak bina + 10 giriş)
-- =============================================================================
DO $$
DECLARE
  v_ktu_id UUID;
  v_npts INT;
  v_focus INT;
  v_entrances INT;
  v_outside_entrances INT;
BEGIN
  SELECT id, extensions.ST_NPoints(extensions.ST_ExteriorRing(boundary))
  INTO v_ktu_id, v_npts
  FROM public.campuses
  WHERE slug = 'ktu-kanuni';

  IF v_ktu_id IS NULL THEN
    RAISE EXCEPTION 'FAIL [0]: ktu-kanuni campus missing from public.campuses (run seed.sql)';
  END IF;
  IF v_npts <> 13 THEN
    RAISE EXCEPTION 'FAIL [0]: ktu-kanuni boundary must be the 13-point polygon (got %)', v_npts;
  END IF;

  SELECT COUNT(*) INTO v_focus FROM public.buildings WHERE campus_id = v_ktu_id AND code LIKE 'KTU-%';
  SELECT COUNT(*) INTO v_entrances
  FROM public.building_entrances e
  JOIN public.buildings b ON b.id = e.building_id
  WHERE b.campus_id = v_ktu_id AND b.code LIKE 'KTU-%';

  SELECT COUNT(*) INTO v_outside_entrances
  FROM public.building_entrances e
  JOIN public.buildings b ON b.id = e.building_id
  JOIN public.campuses c ON c.id = b.campus_id
  WHERE c.id = v_ktu_id AND NOT extensions.ST_Covers(c.boundary, e.location);

  IF v_focus <> 5 THEN
    RAISE EXCEPTION 'FAIL [0]: Expected 5 focus buildings in seed.sql (got %)', v_focus;
  END IF;
  IF v_entrances <> 10 THEN
    RAISE EXCEPTION 'FAIL [0]: Expected 10 focus building entrances in seed.sql (got %)', v_entrances;
  END IF;
  IF v_outside_entrances <> 0 THEN
    RAISE EXCEPTION 'FAIL [0]: % seeded entrances lie outside ktu-kanuni boundary', v_outside_entrances;
  END IF;
END $$;

-- =============================================================================
-- 1. Deterministik sentetik test kampüsü ve grafı (`test-routing-fixture`)
-- =============================================================================
DO $$
DECLARE
  v_cid UUID;
  v_b_a UUID;
  v_b_b UUID;
  v_n1 BIGINT;
  v_n2 BIGINT;
  v_n3 BIGINT;
  v_n4 BIGINT;
  v_n5 BIGINT;
  v_n6 BIGINT;
  v_n7 BIGINT;
  v_n8 BIGINT;
BEGIN
  INSERT INTO public.campuses (slug, name, boundary, center)
  VALUES (
    'test-routing-fixture',
    'Deterministik Test Kampüsü',
    extensions.ST_GeomFromText(
      'POLYGON((39.7000 40.9000, 39.7100 40.9000, 39.7100 40.9100, 39.7000 40.9100, 39.7000 40.9000))',
      4326
    ),
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.7020, 40.9050), 4326)
  )
  RETURNING id INTO v_cid;

  INSERT INTO public.buildings (campus_id, name, code, centroid)
  VALUES (v_cid, 'Test Bina A', 'TST-A', extensions.ST_SetSRID(extensions.ST_MakePoint(39.7010, 40.9050), 4326))
  RETURNING id INTO v_b_a;

  INSERT INTO public.buildings (campus_id, name, code, centroid)
  VALUES (v_cid, 'Test Bina B', 'TST-B', extensions.ST_SetSRID(extensions.ST_MakePoint(39.7030, 40.9050), 4326))
  RETURNING id INTO v_b_b;

  INSERT INTO public.building_entrances (building_id, label, location, is_main, is_accessible)
  VALUES
    (v_b_a, 'Bina A Giriş', extensions.ST_SetSRID(extensions.ST_MakePoint(39.7010, 40.9050), 4326), TRUE, TRUE),
    (v_b_b, 'Bina B Giriş', extensions.ST_SetSRID(extensions.ST_MakePoint(39.7030, 40.9050), 4326), TRUE, TRUE);

  -- Ana bileşen düğümleri (raw=1, wc=1)
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7010, 40.9050), 4326), 1, 1) RETURNING id INTO v_n1;
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7030, 40.9050), 4326), 1, 1) RETURNING id INTO v_n2;
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7020, 40.9060), 4326), 1, 1) RETURNING id INTO v_n3;
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7020, 40.9040), 4326), 1, 1) RETURNING id INTO v_n4;
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7010, 40.9042), 4326), 1, NULL) RETURNING id INTO v_n5;
  -- Farklı highway türlerini düz hatta test etmek için N2 -> N6 (footway 100m) -> N7 (residential 100m)
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7042, 40.9050), 4326), 1, 1) RETURNING id INTO v_n6;
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7054, 40.9050), 4326), 1, 1) RETURNING id INTO v_n7;
  -- Tek yönlü erişilebilir kenar (no_route testi: N7 -> N8 sadece ileri yön açık, N8 -> N7 kapalı)
  INSERT INTO routing.outdoor_nodes (campus_id, geom, raw_component_id, wheelchair_component_id)
  VALUES (v_cid, extensions.ST_SetSRID(extensions.ST_MakePoint(39.7066, 40.9050), 4326), 1, 1) RETURNING id INTO v_n8;

  -- Kenar 1: Doğrudan merdivenli kestirme (N1 <-> N2, 100 m; hareket_kisitli geçilemez)
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, highway, road_name,
    cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES (
    v_cid, v_n1, v_n2,
    extensions.ST_GeomFromText('LINESTRING(39.7010 40.9050, 39.7030 40.9050)', 4326),
    100.0, TRUE, 'steps', 'Merdiven Kestirme',
    100.0, 100.0, -1.0, -1.0
  );

  -- Kenar 2 & 3: Kuzey düz erişilebilir yol (N1 -> N3 -> N2, 100 + 100 = 200 m)
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, slope_pct, width_cm, curb_height_cm,
    highway, road_name, cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES
  (
    v_cid, v_n1, v_n3,
    extensions.ST_GeomFromText('LINESTRING(39.7010 40.9050, 39.7020 40.9060)', 4326),
    100.0, FALSE, 0.0, 180.0, 0.0,
    'footway', 'Kuzey Düz Yol', 100.0, 100.0, 100.0, 100.0
  ),
  (
    v_cid, v_n3, v_n2,
    extensions.ST_GeomFromText('LINESTRING(39.7020 40.9060, 39.7030 40.9050)', 4326),
    100.0, FALSE, 0.0, 180.0, 0.0,
    'footway', 'Kuzey Düz Yol', 100.0, 100.0, 100.0, 100.0
  );

  -- Kenar 4 & 5: Güney eğimli koridor (N1 -> N4 -> N2, 70 + 70 = 140 m)
  -- Yokuş yukarı (N1->N4->N2): maliyet 210 + 210 = 420 (> 200 -> kuzey seçilir)
  -- Yokuş aşağı (N2->N4->N1):  maliyet 77 + 77 = 154 (< 200 -> güney seçilir)
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, slope_pct, width_cm, curb_height_cm,
    highway, road_name, cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES
  (
    v_cid, v_n1, v_n4,
    extensions.ST_GeomFromText('LINESTRING(39.7010 40.9050, 39.7020 40.9040)', 4326),
    70.0, FALSE, 6.5, 160.0, 0.0,
    'footway', 'Güney Yokuşu', 70.0, 70.0, 210.0, 77.0
  ),
  (
    v_cid, v_n4, v_n2,
    extensions.ST_GeomFromText('LINESTRING(39.7020 40.9040, 39.7030 40.9050)', 4326),
    70.0, FALSE, 6.5, 160.0, 0.0,
    'footway', 'Güney Yokuşu', 70.0, 70.0, 210.0, 77.0
  );

  -- Kenar 6: Yüksek bordürlü (curb_height_cm = 5.0) geçilemez yan yol
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, curb_height_cm,
    highway, road_name, cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES (
    v_cid, v_n1, v_n5,
    extensions.ST_GeomFromText('LINESTRING(39.7010 40.9050, 39.7010 40.9042)', 4326),
    50.0, FALSE, 5.0,
    'footway', 'Yüksek Bordürlü Yol', 50.0, 50.0, -1.0, -1.0
  );

  -- Kenar 7 & 8: Aynı düz hat (0° dönüş) ama FARKLI yol türleri: footway (100 m) -> residential (100 m)
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, highway, road_name,
    cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES
  (
    v_cid, v_n2, v_n6,
    extensions.ST_GeomFromText('LINESTRING(39.7030 40.9050, 39.7042 40.9050)', 4326),
    100.0, FALSE, 'footway', NULL,
    100.0, 100.0, 100.0, 100.0
  ),
  (
    v_cid, v_n6, v_n7,
    extensions.ST_GeomFromText('LINESTRING(39.7042 40.9050, 39.7054 40.9050)', 4326),
    100.0, FALSE, 'residential', NULL,
    100.0, 100.0, 100.0, 100.0
  );

  -- Kenar 9: Tek yönlü kenar (N7 -> N8 geçilebilir, ters yön N8 -> N7 kapalı -> route.error.no_route testi)
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, highway, road_name,
    cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES (
    v_cid, v_n7, v_n8,
    extensions.ST_GeomFromText('LINESTRING(39.7054 40.9050, 39.7066 40.9050)', 4326),
    100.0, FALSE, 'footway', NULL,
    100.0, 100.0, 100.0, -1.0
  );

  -- Ayar tabanlı eşikler: max_snap = 40 m, hareket_kisitli = 40 m/dk, standart = 80 m/dk
  INSERT INTO routing.campus_graph_meta (
    campus_id, thresholds_standard, main_raw_component_id, main_wheelchair_component_id,
    max_snap_distance_m, same_location_tolerance_m, profile_speeds_m_per_min
  ) VALUES (
    v_cid, 'TS 9111 Test', 1, 1,
    40.0, 1.0, '{"hareket_kisitli": 40.0, "standart": 80.0}'::jsonb
  );
END $$;

-- Aşağıdaki tüm API testleri oturum açmamış mobil istemci (`anon`) rolüyle koşar
SET LOCAL ROLE anon;

-- =============================================================================
-- Test 2: Merdiven dışlama + asimetrik eğim yönü + ayar hızı + i18n alanları
-- =============================================================================
DO $$
DECLARE
  v_std JSONB;
  v_up  JSONB;
  v_dn  JSONB;
  v_step0 JSONB;
BEGIN
  v_std := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-B', 'standart');
  IF (v_std->'summary'->>'total_distance_m')::numeric <> 100.0 THEN
    RAISE EXCEPTION 'FAIL [2a]: standart must take 100m stairs shortcut (got %)', v_std->'summary'->>'total_distance_m';
  END IF;
  IF (v_std->'summary'->>'steps_segments_count')::int <> 1 THEN
    RAISE EXCEPTION 'FAIL [2a]: standart shortcut must report 1 stairs segment';
  END IF;
  IF (v_std->'summary'->>'estimated_duration_min')::numeric <> 1.3 THEN
    RAISE EXCEPTION 'FAIL [2a]: standart duration must use config speed 80 m/min (got %)', v_std->'summary'->>'estimated_duration_min';
  END IF;

  v_up := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-B', 'hareket_kisitli');
  IF (v_up->'summary'->>'steps_segments_count')::int <> 0 THEN
    RAISE EXCEPTION 'FAIL [2b]: hareket_kisitli must avoid stairs';
  END IF;
  IF (v_up->'summary'->>'total_distance_m')::numeric <> 200.0 THEN
    RAISE EXCEPTION 'FAIL [2b]: uphill must avoid steep south hill and take 200m north route (got %)', v_up->'summary'->>'total_distance_m';
  END IF;
  IF (v_up->'summary'->>'estimated_duration_min')::numeric <> 5.0 THEN
    RAISE EXCEPTION 'FAIL [2b]: duration must reflect config speed 40 m/min (got %)', v_up->'summary'->>'estimated_duration_min';
  END IF;

  v_dn := public.calculate_route_between_buildings('test-routing-fixture', 'TST-B', 'TST-A', 'hareket_kisitli');
  IF (v_dn->'summary'->>'steps_segments_count')::int <> 0 THEN
    RAISE EXCEPTION 'FAIL [2c]: downhill route must have 0 stairs';
  END IF;
  IF (v_dn->'summary'->>'total_distance_m')::numeric <> 140.0 THEN
    RAISE EXCEPTION 'FAIL [2c]: downhill must prefer lower-cost 140m south slope (got %)', v_dn->'summary'->>'total_distance_m';
  END IF;

  v_step0 := v_up->'written_steps'->0;
  IF NOT (v_up->'polyline'->0 ? 'latitude' AND v_up->'polyline'->0 ? 'longitude') THEN
    RAISE EXCEPTION 'FAIL [2d]: polyline must match MapCoordinate';
  END IF;
  IF NOT (v_step0 ? 'turn' AND v_step0 ? 'distance_m' AND v_step0 ? 'instruction_key' AND v_step0 ? 'instruction_params' AND v_step0 ? 'highway_key') THEN
    RAISE EXCEPTION 'FAIL [2d]: written_steps must include structured i18n fields';
  END IF;
  IF v_step0->>'instruction_key' <> 'route.step.start' THEN
    RAISE EXCEPTION 'FAIL [2d]: first step instruction_key must be route.step.start';
  END IF;
END $$;

-- =============================================================================
-- Test 3: Farklı yol türleri (footway -> residential, 0° düz devam) tek adımda birleşmemeli
-- =============================================================================
DO $$
DECLARE
  v_hw JSONB;
BEGIN
  v_hw := public.calculate_route(
    'test-routing-fixture',
    40.9050, 39.7030,
    40.9050, 39.7054,
    'hareket_kisitli'
  );
  -- Beklenen 3 adım: [0] footway (100m), [1] residential (100m), [2] arrive (0m)
  IF jsonb_array_length(v_hw->'written_steps') <> 3 THEN
    RAISE EXCEPTION 'FAIL [3]: footway -> residential straight segments must NOT merge into 1 step (got % steps: %)',
      jsonb_array_length(v_hw->'written_steps'), v_hw->'written_steps';
  END IF;
  IF (v_hw->'written_steps'->0->>'highway') <> 'footway'
     OR (v_hw->'written_steps'->1->>'highway') <> 'residential' THEN
    RAISE EXCEPTION 'FAIL [3]: expected step[0]=footway and step[1]=residential (got %, %)',
      v_hw->'written_steps'->0->>'highway', v_hw->'written_steps'->1->>'highway';
  END IF;
END $$;

-- =============================================================================
-- Test 4: Kenar ortası (mid-edge) bağlanma + kullanıcının gerçek konumundan başlayan polyline
-- =============================================================================
DO $$
DECLARE
  v_mid JSONB;
  v_first_pt JSONB;
  v_last_pt JSONB;
BEGIN
  v_mid := public.calculate_route(
    'test-routing-fixture',
    40.90552, 39.70148,
    40.90500, 39.70300,
    'hareket_kisitli'
  );
  IF NOT ((v_mid->'summary'->>'total_distance_m')::numeric BETWEEN 145.0 AND 155.0) THEN
    RAISE EXCEPTION 'FAIL [4]: mid-edge snapping must yield ~150m (got %)', v_mid->'summary'->>'total_distance_m';
  END IF;
  IF NOT ((v_mid->'start'->>'edge_fraction')::numeric BETWEEN 0.45 AND 0.55) THEN
    RAISE EXCEPTION 'FAIL [4]: start edge_fraction should be ~0.5 (got %)', v_mid->'start'->>'edge_fraction';
  END IF;
  IF NOT (v_mid->'start' ? 'snapped_point') THEN
    RAISE EXCEPTION 'FAIL [4]: start metadata must include snapped_point';
  END IF;

  v_first_pt := v_mid->'polyline'->0;
  v_last_pt  := v_mid->'polyline'->(jsonb_array_length(v_mid->'polyline') - 1);
  IF ABS((v_first_pt->>'latitude')::numeric - 40.90552) >= 0.00001
     OR ABS((v_first_pt->>'longitude')::numeric - 39.70148) >= 0.00001 THEN
    RAISE EXCEPTION 'FAIL [4]: polyline must start at exact user coordinate (got %)', v_first_pt;
  END IF;
  IF ABS((v_last_pt->>'latitude')::numeric - 40.90500) >= 0.00001
     OR ABS((v_last_pt->>'longitude')::numeric - 39.70300) >= 0.00001 THEN
    RAISE EXCEPTION 'FAIL [4]: polyline must end at exact destination coordinate (got %)', v_last_pt;
  END IF;
END $$;

-- =============================================================================
-- Test 5: Makine okunur hata anahtarları (PG_EXCEPTION_DETAIL = route.error.*)
-- =============================================================================
DO $$
DECLARE
  v_detail TEXT;
BEGIN
  -- 5a: route.error.invalid_profile
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', 40.9050, 39.7010, 40.9050, 39.7030, 'gorme_engelli');
    RAISE EXCEPTION 'FAIL [5a]: Expected invalid_profile to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.invalid_profile' THEN
      RAISE EXCEPTION 'FAIL [5a]: Expected DETAIL route.error.invalid_profile, got "%"', v_detail;
    END IF;
  END;

  -- 5b: route.error.invalid_coordinates (NULL)
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', NULL, 39.7010, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5b]: Expected NULL coordinate to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.invalid_coordinates' THEN
      RAISE EXCEPTION 'FAIL [5b]: Expected DETAIL route.error.invalid_coordinates, got "%"', v_detail;
    END IF;
  END;

  -- 5c: route.error.invalid_coordinates (NaN)
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', 'NaN'::double precision, 39.7010, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5c]: Expected NaN coordinate to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.invalid_coordinates' THEN
      RAISE EXCEPTION 'FAIL [5c]: Expected DETAIL route.error.invalid_coordinates, got "%"', v_detail;
    END IF;
  END;

  -- 5d: route.error.campus_not_found
  BEGIN
    PERFORM public.calculate_route('bilinmeyen-kampus', 40.9050, 39.7010, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5d]: Expected unknown campus to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.campus_not_found' THEN
      RAISE EXCEPTION 'FAIL [5d]: Expected DETAIL route.error.campus_not_found, got "%"', v_detail;
    END IF;
  END;

  -- 5e: route.error.out_of_campus
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', 41.05, 39.60, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5e]: Expected out-of-campus start to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.out_of_campus' THEN
      RAISE EXCEPTION 'FAIL [5e]: Expected DETAIL route.error.out_of_campus, got "%"', v_detail;
    END IF;
  END;

  -- 5f: route.error.too_far_from_path (> 40m config sınırı)
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', 40.9090, 39.7090, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5f]: Expected too_far_from_path to fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.too_far_from_path' THEN
      RAISE EXCEPTION 'FAIL [5f]: Expected DETAIL route.error.too_far_from_path, got "%"', v_detail;
    END IF;
  END;

  -- 5g: route.error.no_route (tek yönlü kenardan ters yöne dönüş yok: N8 -> N2)
  BEGIN
    PERFORM public.calculate_route('test-routing-fixture', 40.9050, 39.7066, 40.9050, 39.7030, 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5g]: Expected no_route on blocked reverse one-way edge';
  EXCEPTION WHEN SQLSTATE 'P0002' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.no_route' THEN
      RAISE EXCEPTION 'FAIL [5g]: Expected DETAIL route.error.no_route, got "%"', v_detail;
    END IF;
  END;

  -- 5h: route.error.building_not_found
  BEGIN
    PERFORM public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'YOK-99', 'hareket_kisitli');
    RAISE EXCEPTION 'FAIL [5h]: Expected building_not_found to fail';
  EXCEPTION WHEN SQLSTATE 'P0002' THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    IF v_detail IS DISTINCT FROM 'route.error.building_not_found' THEN
      RAISE EXCEPTION 'FAIL [5h]: Expected DETAIL route.error.building_not_found, got "%"', v_detail;
    END IF;
  END;
END $$;

-- =============================================================================
-- Test 6: Aynı nokta / aynı bina -> hata değil 0 m varış yanıtı
-- =============================================================================
DO $$
DECLARE
  v_same_coord JSONB;
  v_same_bldg  JSONB;
BEGIN
  v_same_coord := public.calculate_route('test-routing-fixture', 40.9055, 39.7015, 40.9055, 39.7015, 'hareket_kisitli');
  IF (v_same_coord->>'already_at_destination')::boolean IS DISTINCT FROM TRUE
     OR (v_same_coord->'summary'->>'total_distance_m')::numeric <> 0
     OR (v_same_coord->'written_steps'->0->>'instruction_key') <> 'route.step.already_at_destination' THEN
    RAISE EXCEPTION 'FAIL [6a]: same coord arrival response mismatch: %', v_same_coord;
  END IF;

  v_same_bldg := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-A', 'hareket_kisitli');
  IF (v_same_bldg->>'already_at_destination')::boolean IS DISTINCT FROM TRUE
     OR (v_same_bldg->'summary'->>'total_distance_m')::numeric <> 0 THEN
    RAISE EXCEPTION 'FAIL [6b]: same building arrival response mismatch: %', v_same_bldg;
  END IF;
END $$;

-- =============================================================================
-- Test 7: `anon` rolü `routing.*` ham graf tablolarını doğrudan okuyamamalı
-- =============================================================================
DO $$
BEGIN
  PERFORM COUNT(*) FROM routing.outdoor_edges;
  RAISE EXCEPTION 'FAIL [7]: anon should not have direct SELECT on routing.outdoor_edges';
EXCEPTION
  WHEN insufficient_privilege THEN NULL;
END $$;

-- =============================================================================
-- Test 8 (İsteğe bağlı): Canlı KTÜ grafı yüklüyse kırılgan olmayan yapısal duman testi
-- =============================================================================
DO $$
DECLARE
  v_has_ktu BOOLEAN;
  v_std JSONB;
  v_acc JSONB;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM public.campuses c WHERE c.slug = 'ktu-kanuni'
  ) AND EXISTS (
    SELECT 1 FROM public.buildings WHERE code = 'KTU-REK'
  ) INTO v_has_ktu;

  IF v_has_ktu THEN
    BEGIN
      v_std := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'standart');
      v_acc := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'hareket_kisitli');
      IF (v_acc->'summary'->>'steps_segments_count')::int <> 0 THEN
        RAISE EXCEPTION 'FAIL [8]: live KTU hareket_kisitli used stairs';
      END IF;
      IF (v_std->'summary'->>'total_distance_m')::numeric <= 0
         OR (v_acc->'summary'->>'total_distance_m')::numeric <= 0 THEN
        RAISE EXCEPTION 'FAIL [8]: live KTU distances must be > 0';
      END IF;
    EXCEPTION
      WHEN SQLSTATE '22023' THEN
        -- CI'da OSM grafı yüklenmediğinde ktu-kanuni için campus_graph_meta boş olur; normaldir.
        NULL;
    END;
  END IF;
END $$;

ROLLBACK;
