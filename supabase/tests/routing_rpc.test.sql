-- T-16: Tamamen bağımsız (deterministik fixture), CI-uyumlu rotalama SQL test paketi
-- * Canlı OSM verisine veya kırılgan mesafe aralıklarına bağımlı değildir; kendi sentetik
--   test kampüsünü (`test-routing-fixture`) işlem içinde kurar ve ROLLBACK ile geri alır.
-- * Test edilenler:
--   1) anon rolü + RLS izolasyonu (routing.* doğrudan okunamaz)
--   2) Merdiven dışlama (standart=100 m / 1 merdiven vs hareket_kisitli=200 m / 0 merdiven)
--   3) Asimetrik eğim yönü (yokuş yukarı != yokuş aşağı: güney yokuşu çıkarken elenir, inerken seçilir)
--   4) Kenar ortası bağlanma (mid-edge snap) + kullanıcının gerçek konumundan başlayan polyline
--   5) Ayar tabanlı eşikler (max_snap_distance_m ve profile_speeds_m_per_min SQL'e gömülü değil)
--   6) Kampüs sınırı (ST_Covers), NULL/NaN/aralık dışı koordinat ve desteklenmeyen profil -> 22023
--   7) Aynı konum / aynı bina -> 0 m varış yanıtı (already_at_destination = true)
--   8) i18n yapılandırılmış adım alanları (instruction_key, instruction_params, highway_key)
--   9) seed.sql kampüs poligonu 13 noktalı KTÜ sınırı + 5 odak bina + 10 giriş kontrolü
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

  ASSERT v_ktu_id IS NOT NULL, 'FAIL [0]: ktu-kanuni campus missing from public.campuses (run seed.sql)';
  ASSERT v_npts = 13, 'FAIL [0]: ktu-kanuni boundary must be the 13-point polygon synced with ktu_kanuni_polygon.geojson';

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

  ASSERT v_focus = 5, 'FAIL [0]: Expected 5 focus buildings in seed.sql';
  ASSERT v_entrances = 10, 'FAIL [0]: Expected 10 focus building entrances in seed.sql';
  ASSERT v_outside_entrances = 0, 'FAIL [0]: All seeded entrances must lie inside ktu-kanuni boundary';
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

  -- Düğümler (tümü tek bağlı bileşende: raw=1, wc=1)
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

  -- Kenar 2 & 3: Kuzey düz erişilebilir yol (N1 -> N3 -> N2, 100 + 100 = 200 m, maliyet 200 her iki yönde)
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
  -- Yokuş yukarı (N1->N4->N2, slope_pct=+6.5): maliyet 210 + 210 = 420 (> 200, kuzey seçilir)
  -- Yokuş aşağı (N2->N4->N1, reverse):         maliyet 77 + 77 = 154 (< 200, güney seçilir)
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

  -- Kenar 6: Yüksek bordürlü (curb_height_cm = 5.0 > 3.1 cm) geçilemez yan yol
  INSERT INTO routing.outdoor_edges (
    campus_id, source, target, geom, length_m, is_stairs, curb_height_cm,
    highway, road_name, cost, reverse_cost, wheelchair_cost, wheelchair_reverse_cost
  ) VALUES (
    v_cid, v_n1, v_n5,
    extensions.ST_GeomFromText('LINESTRING(39.7010 40.9050, 39.7010 40.9042)', 4326),
    50.0, FALSE, 5.0,
    'footway', 'Yüksek Bordürlü Yol', 50.0, 50.0, -1.0, -1.0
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
-- Test 2: Merdiven dışlama + asimetrik eğim yönü (yokuş yukarı != yokuş aşağı)
--         + ayar dosyasından hız (estimated_duration_min) + i18n alanları
-- =============================================================================
DO $$
DECLARE
  v_std JSONB;
  v_up  JSONB;
  v_dn  JSONB;
  v_step0 JSONB;
BEGIN
  -- Standart: merdivenli kestirme (100 m, 1 merdiven, hız 80 m/dk -> 1.3 dk)
  v_std := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-B', 'standart');
  ASSERT (v_std->'summary'->>'total_distance_m')::numeric = 100.0, 'FAIL [2a]: standart must take 100m stairs shortcut';
  ASSERT (v_std->'summary'->>'steps_segments_count')::int = 1, 'FAIL [2a]: standart shortcut must report 1 stairs segment';
  ASSERT (v_std->'summary'->>'estimated_duration_min')::numeric = 1.3, 'FAIL [2a]: standart duration must use config speed 80 m/min';

  -- hareket_kisitli (TST-A -> TST-B, güney yokuşu YUKARI): düz kuzey yolu seçilmeli (200 m, 0 merdiven, 200/40 = 5.0 dk)
  v_up := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-B', 'hareket_kisitli');
  ASSERT (v_up->'summary'->>'steps_segments_count')::int = 0, 'FAIL [2b]: hareket_kisitli must avoid stairs';
  ASSERT (v_up->'summary'->>'total_distance_m')::numeric = 200.0, 'FAIL [2b]: uphill direction must avoid steep south hill and take 200m flat north route';
  ASSERT (v_up->'summary'->>'estimated_duration_min')::numeric = 5.0, 'FAIL [2b]: duration must reflect config speed 40 m/min (200/40=5.0)';

  -- hareket_kisitli (TST-B -> TST-A, güney yokuşu AŞAĞI): 140 m güney yolu seçilmeli!
  v_dn := public.calculate_route_between_buildings('test-routing-fixture', 'TST-B', 'TST-A', 'hareket_kisitli');
  ASSERT (v_dn->'summary'->>'steps_segments_count')::int = 0, 'FAIL [2c]: downhill route must have 0 stairs';
  ASSERT (v_dn->'summary'->>'total_distance_m')::numeric = 140.0, 'FAIL [2c]: downhill direction must prefer lower-cost 140m south slope';

  -- i18n yapılandırılmış alanlar + MapCoordinate
  v_step0 := v_up->'written_steps'->0;
  ASSERT v_up->'polyline'->0 ? 'latitude' AND v_up->'polyline'->0 ? 'longitude', 'FAIL [2d]: polyline must match MapCoordinate';
  ASSERT v_step0 ? 'turn' AND v_step0 ? 'distance_m' AND v_step0 ? 'instruction_key' AND v_step0 ? 'instruction_params' AND v_step0 ? 'highway_key',
    'FAIL [2d]: written_steps must include structured i18n fields';
  ASSERT v_step0->>'instruction_key' = 'route.step.start', 'FAIL [2d]: first step instruction_key must be route.step.start';
END $$;

-- =============================================================================
-- Test 3: Kenar ortası (mid-edge) bağlanma + kullanıcının gerçek konumundan başlayan polyline
-- =============================================================================
DO $$
DECLARE
  v_mid JSONB;
  v_first_pt JSONB;
  v_last_pt JSONB;
BEGIN
  -- Kuzey Düz Yol'un (N1 -> N3) tam ortasına yakın bir nokta (5 m yan offset):
  -- Kavşağa (N1) geri gitseydi 200 m olurdu; mid-edge snap ile ~150 m olmalı!
  v_mid := public.calculate_route(
    'test-routing-fixture',
    40.90552, 39.70148,
    40.90500, 39.70300,
    'hareket_kisitli'
  );
  ASSERT (v_mid->'summary'->>'total_distance_m')::numeric BETWEEN 145.0 AND 155.0,
    'FAIL [3]: mid-edge snapping must start halfway on edge (~150 m), not backtrack to junction (200 m)';
  ASSERT (v_mid->'start'->>'edge_fraction')::numeric BETWEEN 0.45 AND 0.55,
    'FAIL [3]: start edge_fraction should be ~0.5';
  ASSERT v_mid->'start' ? 'snapped_point', 'FAIL [3]: start metadata must include snapped_point';

  -- Polyline kullanıcının gerçek konumundan başlayıp hedefte bitmeli (boşluk yok)
  v_first_pt := v_mid->'polyline'->0;
  v_last_pt  := v_mid->'polyline'->(jsonb_array_length(v_mid->'polyline') - 1);
  ASSERT ABS((v_first_pt->>'latitude')::numeric - 40.90552) < 0.00001
     AND ABS((v_first_pt->>'longitude')::numeric - 39.70148) < 0.00001,
    'FAIL [3]: polyline must start at exact user coordinate';
  ASSERT ABS((v_last_pt->>'latitude')::numeric - 40.90500) < 0.00001
     AND ABS((v_last_pt->>'longitude')::numeric - 39.70300) < 0.00001,
    'FAIL [3]: polyline must end at exact destination coordinate';
END $$;

-- =============================================================================
-- Test 4: Ayar tabanlı yakınlık sınırı (40 m) ve kampüs sınırı (ST_Covers) -> 22023
-- =============================================================================
DO $$
BEGIN
  -- Kampüs poligonu içinde ama en yakın yoldan ~250 m uzakta (> 40 m config sınırı)
  PERFORM public.calculate_route('test-routing-fixture', 40.9090, 39.7090, 40.9050, 39.7030, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [4a]: Expected snap distance > config max_snap_distance_m (40m) to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN NULL;
END $$;

DO $$
BEGIN
  -- Kampüs poligonu dışında (~13 km uzak)
  PERFORM public.calculate_route('test-routing-fixture', 41.05, 39.60, 40.9050, 39.7030, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [4b]: Expected out-of-campus start to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN NULL;
END $$;

-- =============================================================================
-- Test 5: Boş (NULL), NaN, aralık dışı koordinat ve desteklenmeyen profil -> 22023
-- =============================================================================
DO $$
BEGIN
  PERFORM public.calculate_route('test-routing-fixture', NULL, 39.7010, 40.9050, 39.7030, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [5a]: Expected NULL coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN NULL;
END $$;

DO $$
BEGIN
  PERFORM public.calculate_route('test-routing-fixture', 'NaN'::double precision, 39.7010, 40.9050, 39.7030, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [5b]: Expected NaN coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN NULL;
END $$;

DO $$
BEGIN
  PERFORM public.calculate_route('test-routing-fixture', 40.9050, 39.7010, 40.9050, 39.7030, 'gorme_engelli');
  RAISE EXCEPTION 'FAIL [5c]: Expected unsupported profile to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN NULL;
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
  ASSERT (v_same_coord->>'already_at_destination')::boolean = TRUE, 'FAIL [6a]: same coord must set already_at_destination';
  ASSERT (v_same_coord->'summary'->>'total_distance_m')::numeric = 0, 'FAIL [6a]: same coord distance must be 0';
  ASSERT (v_same_coord->'written_steps'->0->>'instruction_key') = 'route.step.already_at_destination', 'FAIL [6a]: wrong i18n key';

  v_same_bldg := public.calculate_route_between_buildings('test-routing-fixture', 'TST-A', 'TST-A', 'hareket_kisitli');
  ASSERT (v_same_bldg->>'already_at_destination')::boolean = TRUE, 'FAIL [6b]: same building must set already_at_destination';
  ASSERT (v_same_bldg->'summary'->>'total_distance_m')::numeric = 0, 'FAIL [6b]: same building distance must be 0';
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
    SELECT 1 FROM public.campuses c
    WHERE c.slug = 'ktu-kanuni'
  ) AND EXISTS (
    SELECT 1 FROM public.buildings WHERE code = 'KTU-REK'
  ) INTO v_has_ktu;

  IF v_has_ktu THEN
    BEGIN
      v_std := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'standart');
      v_acc := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'hareket_kisitli');
      ASSERT (v_acc->'summary'->>'steps_segments_count')::int = 0, 'FAIL [8]: live KTU hareket_kisitli used stairs';
      ASSERT (v_std->'summary'->>'total_distance_m')::numeric > 0, 'FAIL [8]: live KTU standart distance must be > 0';
      ASSERT (v_acc->'summary'->>'total_distance_m')::numeric > 0, 'FAIL [8]: live KTU hareket_kisitli distance must be > 0';
    EXCEPTION
      WHEN SQLSTATE '22023' THEN
        -- CI'da OSM grafı yüklenmediğinde ktu-kanuni için campus_graph_meta boş olur; normaldir.
        NULL;
    END;
  END IF;
END $$;

ROLLBACK;
