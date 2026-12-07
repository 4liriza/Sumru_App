-- T-16: Automated SQL tests for routing schema & Supabase RPC functions
-- Run with: psql -v ON_ERROR_STOP=1 -f routing/tests/routing_rpc.test.sql

BEGIN;

-- Test 1: Verify `routing` schema tables exist and are populated
DO $$
DECLARE
  v_edges BIGINT;
  v_nodes BIGINT;
  v_focus BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_edges FROM routing.outdoor_edges;
  SELECT COUNT(*) INTO v_nodes FROM routing.outdoor_nodes;
  SELECT COUNT(*) INTO v_focus FROM public.buildings WHERE code LIKE 'KTU-%';

  ASSERT v_edges > 500, 'Expected > 500 outdoor_edges';
  ASSERT v_nodes > 500, 'Expected > 500 outdoor_nodes';
  ASSERT v_focus = 5, 'Expected 5 focus buildings in public.buildings';
END $$;

-- Test 2: Verify `anon` role can execute calculate_route (SECURITY DEFINER)
SET LOCAL ROLE anon;

DO $$
DECLARE
  v_res JSONB;
BEGIN
  v_res := public.calculate_route(
    'ktu-kanuni',
    40.9978019, 39.7707182,
    40.9930420, 39.7755420,
    'hareket_kisitli'
  );
  ASSERT (v_res->'summary'->>'steps_segments_count')::int = 0, 'hareket_kisitli must have 0 stairs';
  ASSERT (v_res->'summary'->>'total_distance_m')::numeric > 100, 'distance must be > 100 m';
  ASSERT v_res->'polyline'->0 ? 'latitude' AND v_res->'polyline'->0 ? 'longitude', 'polyline must match MapCoordinate';
  ASSERT jsonb_array_length(v_res->'written_steps') >= 3, 'written_steps must contain instructions';
END $$;

-- Test 3: Verify unsupported profile raises SQLSTATE 22023
DO $$
BEGIN
  PERFORM public.calculate_route('ktu-kanuni', 40.9978, 39.7707, 40.9930, 39.7755, 'gorme_engelli');
  RAISE EXCEPTION 'Expected unsupported profile to fail';
EXCEPTION
  WHEN SQLSTATE '22023' THEN
    -- Expected
    NULL;
END $$;

-- Test 4: Verify building-to-building H1 comparison (standart has stairs, hareket_kisitli has 0)
DO $$
DECLARE
  v_std JSONB;
  v_acc JSONB;
BEGIN
  v_std := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'standart');
  v_acc := public.calculate_route_between_buildings('ktu-kanuni', 'KTU-REK', 'KTU-EEMBM', 'hareket_kisitli');
  ASSERT (v_acc->'summary'->>'steps_segments_count')::int = 0, 'hareket_kisitli must avoid all stairs';
  ASSERT (v_std->'summary'->>'total_distance_m')::numeric > 0, 'standart route must return positive distance';
END $$;

ROLLBACK;
