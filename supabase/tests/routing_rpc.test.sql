-- T-16: Rotalama şeması, güvenlik (anon/RLS), sınır doğrulaması, i18n ve H1 kıyaslama testleri
-- Tüm işlemler ROLLBACK ile geri alınır; veritabanında kalıcı test verisi bırakmaz.
-- Çalıştırma: psql -v ON_ERROR_STOP=1 -f supabase/tests/routing_rpc.test.sql

BEGIN;

-- Test 1: `routing` tabloları ve `seed.sql` odak binaları yüklü olmalı
DO $$
DECLARE
  v_edges BIGINT;
  v_nodes BIGINT;
  v_focus BIGINT;
  v_entrances BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_edges FROM routing.outdoor_edges;
  SELECT COUNT(*) INTO v_nodes FROM routing.outdoor_nodes;
  SELECT COUNT(*) INTO v_focus FROM public.buildings WHERE code LIKE 'KTU-%';
  SELECT COUNT(*) INTO v_entrances
  FROM public.building_entrances e
  JOIN public.buildings b ON b.id = e.building_id
  WHERE b.code LIKE 'KTU-%';

  ASSERT v_edges > 500, 'FAIL [1]: Expected > 500 outdoor_edges';
  ASSERT v_nodes > 500, 'FAIL [1]: Expected > 500 outdoor_nodes';
  ASSERT v_focus = 5, 'FAIL [1]: Expected 5 focus buildings in public.buildings';
  ASSERT v_entrances = 10, 'FAIL [1]: Expected 10 entrances in public.building_entrances';
END $$;

-- Aşağıdaki tüm API testleri oturum açmamış mobil istemci (`anon`) rolüyle koşar
SET LOCAL ROLE anon;

-- Test 2: `anon` rolü `calculate_route` çağırabilmeli; polyline + i18n alanları eksiksiz olmalı
DO $$
DECLARE
  v_res JSONB;
  v_step0 JSONB;
BEGIN
  v_res := public.calculate_route(
    'ktu-kanuni',
    40.9978019, 39.7707182,
    40.9930420, 39.7755420,
    'hareket_kisitli'
  );
  ASSERT (v_res->>'already_at_destination')::boolean = FALSE, 'FAIL [2]: already_at_destination must be false';
  ASSERT (v_res->'summary'->>'steps_segments_count')::int = 0, 'FAIL [2]: hareket_kisitli must have 0 stairs';
  ASSERT (v_res->'summary'->>'total_distance_m')::numeric > 100, 'FAIL [2]: distance must be > 100 m';
  ASSERT v_res->'polyline'->0 ? 'latitude' AND v_res->'polyline'->0 ? 'longitude', 'FAIL [2]: polyline must match MapCoordinate';
  ASSERT jsonb_array_length(v_res->'written_steps') >= 3, 'FAIL [2]: written_steps must contain instructions';

  v_step0 := v_res->'written_steps'->0;
  ASSERT v_step0 ? 'turn' AND v_step0 ? 'distance_m' AND v_step0 ? 'instruction_key' AND v_step0 ? 'instruction_params',
    'FAIL [2]: written_steps must include structured i18n fields';
  ASSERT v_step0->>'instruction_key' = 'route.step.start', 'FAIL [2]: first step instruction_key must be route.step.start';
END $$;

-- Test 3: Desteklenmeyen profil (`gorme_engelli`) açık SQLSTATE 22023 dönmeli
DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', 40.9978, 39.7707, 40.9930, 39.7755, 'gorme_engelli');
  RAISE EXCEPTION 'FAIL [3]: Expected unsupported profile to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    NULL;
END $$;

-- Test 4: H1 karşılaştırması (KTU-REK -> KTU-EEMBM: standart ~723.4m/2 merdiven vs hareket_kisitli ~844.6m/0 merdiven)
DO $$
DECLARE
  v_std JSONB;
  v_acc JSONB;
  v_std_dist NUMERIC;
  v_acc_dist NUMERIC;
  v_std_stairs INT;
  v_acc_stairs INT;
BEGIN
  v_std := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'standart');
  v_acc := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'hareket_kisitli');

  v_std_dist   := (v_std->'summary'->>'total_distance_m')::numeric;
  v_acc_dist   := (v_acc->'summary'->>'total_distance_m')::numeric;
  v_std_stairs := (v_std->'summary'->>'steps_segments_count')::int;
  v_acc_stairs := (v_acc->'summary'->>'steps_segments_count')::int;

  ASSERT v_std_stairs >= 1, 'FAIL [4]: standart H1 route must include stairs (expected 2)';
  ASSERT v_acc_stairs = 0,  'FAIL [4]: hareket_kisitli H1 route must have 0 stairs';
  ASSERT v_std_dist BETWEEN 710 AND 740, 'FAIL [4]: standart distance out of expected H1 range (~723.4 m)';
  ASSERT v_acc_dist BETWEEN 830 AND 860, 'FAIL [4]: hareket_kisitli distance out of expected H1 range (~844.6 m)';
  ASSERT v_acc_dist > v_std_dist, 'FAIL [4]: wheelchair detour should be longer than stairs shortcut';
END $$;

-- Test 5: Kampüs dışından istek (41.05, 39.60 ~ 13 km uzak) açık SQLSTATE 22023 dönmeli
DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', 41.05, 39.60, 40.9930420, 39.7755420, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [5a]: Expected out-of-campus start coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    NULL;
END $$;

DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', 40.9978019, 39.7707182, 41.05, 39.60, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [5b]: Expected out-of-campus end coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    NULL;
END $$;

-- Test 6: Boş (NULL) veya geçersiz aralıklı koordinat açık SQLSTATE 22023 dönmeli
DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', NULL, 39.7707, 40.9930, 39.7755, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [6a]: Expected NULL coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    NULL;
END $$;

DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', 999.0, 39.7707, 40.9930, 39.7755, 'hareket_kisitli');
  RAISE EXCEPTION 'FAIL [6b]: Expected out-of-range coordinate to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    NULL;
END $$;

-- Test 7: Başlangıç ve hedef aynı düğüme düşerse hata değil 0 m varış yanıtı dönmeli
DO $$
DECLARE
  v_same_coord JSONB;
  v_same_bldg  JSONB;
BEGIN
  v_same_coord := public.calculate_route('ktu-kanuni', 40.9978019, 39.7707182, 40.9978019, 39.7707182, 'hareket_kisitli');
  ASSERT (v_same_coord->>'already_at_destination')::boolean = TRUE, 'FAIL [7a]: same coord must set already_at_destination';
  ASSERT (v_same_coord->'summary'->>'total_distance_m')::numeric = 0, 'FAIL [7a]: same coord distance must be 0';
  ASSERT (v_same_coord->'written_steps'->0->>'turn') = 'arrive', 'FAIL [7a]: same coord step turn must be arrive';
  ASSERT (v_same_coord->'written_steps'->0->>'instruction_key') = 'route.step.already_at_destination', 'FAIL [7a]: wrong i18n key';

  v_same_bldg := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-REK', 'hareket_kisitli');
  ASSERT (v_same_bldg->>'already_at_destination')::boolean = TRUE, 'FAIL [7b]: same building must set already_at_destination';
  ASSERT (v_same_bldg->'summary'->>'total_distance_m')::numeric = 0, 'FAIL [7b]: same building distance must be 0';
END $$;

-- Test 8: `anon` rolü `routing.*` ham graf tablolarını doğrudan okuyamamalı
DO $$
BEGIN
  PERFORM COUNT(*) FROM routing.outdoor_edges;
  RAISE EXCEPTION 'FAIL [8]: anon should not have direct SELECT on routing.outdoor_edges';
EXCEPTION
  WHEN insufficient_privilege THEN
    NULL;
END $$;

ROLLBACK;
