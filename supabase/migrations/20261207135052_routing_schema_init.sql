-- T-16 / T-48: Sumru Rotalama Şeması (`routing`)
-- Ali'nin `supabase/migrations/20261203000000_init_schema.sql` ve `supabase/docs/er_diagram.png`
-- tasarımıyla birebir uyumludur:
--   * PostGIS + pgRouting `extensions` şemasındadır (`extensions.geometry`).
--   * Kampüs kimliği `public.campuses(id)` (UUID) foreign key ile bağlanır.
--   * Binalar ve girişler `public.buildings` ve `public.building_entrances` tablolarındadır.
--   * Rotalama tabloları ER diyagramındaki 4 ana tablo adıyla `routing` şemasındadır:
--       1) routing.osm_import_runs
--       2) routing.raw_edges
--       3) routing.outdoor_nodes
--       4) routing.outdoor_edges

CREATE SCHEMA IF NOT EXISTS routing;

-- 1. OSM İçe Aktarma Çalıştırma Kayıtları (ER: routing.osm_import_runs)
CREATE TABLE IF NOT EXISTS routing.osm_import_runs (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE CASCADE,
  imported_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  query_text TEXT NOT NULL,
  notes TEXT
);

CREATE INDEX IF NOT EXISTS idx_osm_import_runs_campus
  ON routing.osm_import_runs (campus_id, imported_at DESC);

-- 2. Ham OSM Kenarları (ER: routing.raw_edges)
CREATE TABLE IF NOT EXISTS routing.raw_edges (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id BIGINT NOT NULL REFERENCES routing.osm_import_runs(id) ON DELETE CASCADE,
  osm_id BIGINT,
  tags JSONB,
  geom extensions.geometry(LineString, 4326) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_raw_edges_run ON routing.raw_edges (run_id);
CREATE INDEX IF NOT EXISTS idx_raw_edges_geom ON routing.raw_edges USING GIST (geom);

-- 3. Dış Mekân Düğümleri (ER: routing.outdoor_nodes)
CREATE TABLE IF NOT EXISTS routing.outdoor_nodes (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE CASCADE,
  geom extensions.geometry(Point, 4326) NOT NULL,
  entrance_id UUID REFERENCES public.building_entrances(id) ON DELETE SET NULL,
  raw_component_id BIGINT,
  wheelchair_component_id BIGINT
);

CREATE INDEX IF NOT EXISTS idx_outdoor_nodes_campus ON routing.outdoor_nodes (campus_id);
CREATE INDEX IF NOT EXISTS idx_outdoor_nodes_geom ON routing.outdoor_nodes USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_outdoor_nodes_raw_comp ON routing.outdoor_nodes (campus_id, raw_component_id);
CREATE INDEX IF NOT EXISTS idx_outdoor_nodes_wc_comp ON routing.outdoor_nodes (campus_id, wheelchair_component_id);
CREATE INDEX IF NOT EXISTS idx_outdoor_nodes_entrance ON routing.outdoor_nodes (entrance_id) WHERE entrance_id IS NOT NULL;

-- 4. Dış Mekân Kenarları (ER: routing.outdoor_edges)
CREATE TABLE IF NOT EXISTS routing.outdoor_edges (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE CASCADE,
  source BIGINT NOT NULL REFERENCES routing.outdoor_nodes(id) ON DELETE CASCADE,
  target BIGINT NOT NULL REFERENCES routing.outdoor_nodes(id) ON DELETE CASCADE,
  geom extensions.geometry(LineString, 4326) NOT NULL,
  length_m NUMERIC(8, 2) NOT NULL,
  is_stairs BOOLEAN NOT NULL DEFAULT FALSE,
  slope_pct NUMERIC(5, 2),
  width_cm NUMERIC(6, 2),
  curb_height_cm NUMERIC(5, 2),
  surface TEXT,
  has_tactile_paving BOOLEAN,
  has_handrail BOOLEAN,
  is_safe_crossing BOOLEAN,
  source_type TEXT NOT NULL DEFAULT 'osm'
    CHECK (source_type IN ('osm', 'field', 'verified')),
  confidence_level TEXT NOT NULL DEFAULT 'low'
    CHECK (confidence_level IN ('low', 'med', 'high')),
  accessibility_point_id UUID REFERENCES public.accessibility_points(id) ON DELETE SET NULL,
  -- Yazılı adım listesi ve pgRouting maliyet sütunları
  osm_id BIGINT,
  road_name TEXT,
  highway TEXT,
  cost DOUBLE PRECISION,
  reverse_cost DOUBLE PRECISION,
  wheelchair_cost DOUBLE PRECISION,
  wheelchair_reverse_cost DOUBLE PRECISION
);

CREATE INDEX IF NOT EXISTS idx_outdoor_edges_campus ON routing.outdoor_edges (campus_id);
CREATE INDEX IF NOT EXISTS idx_outdoor_edges_geom ON routing.outdoor_edges USING GIST (geom);
CREATE INDEX IF NOT EXISTS idx_outdoor_edges_src ON routing.outdoor_edges (campus_id, source);
CREATE INDEX IF NOT EXISTS idx_outdoor_edges_tgt ON routing.outdoor_edges (campus_id, target);
CREATE INDEX IF NOT EXISTS idx_outdoor_edges_wc ON routing.outdoor_edges (campus_id) WHERE wheelchair_cost > 0;
CREATE INDEX IF NOT EXISTS idx_outdoor_edges_acc_pt
  ON routing.outdoor_edges (accessibility_point_id) WHERE accessibility_point_id IS NOT NULL;

-- 5. Kampüs Graf Özeti (ana bağlı bileşen ID'leri ve ayar dosyasından aktarılan RPC eşikleri)
CREATE TABLE IF NOT EXISTS routing.campus_graph_meta (
  campus_id UUID PRIMARY KEY REFERENCES public.campuses(id) ON DELETE CASCADE,
  thresholds_standard TEXT NOT NULL DEFAULT 'TS 9111',
  main_raw_component_id BIGINT,
  main_wheelchair_component_id BIGINT,
  max_snap_distance_m DOUBLE PRECISION NOT NULL DEFAULT 100.0,
  same_location_tolerance_m DOUBLE PRECISION NOT NULL DEFAULT 1.0,
  profile_speeds_m_per_min JSONB NOT NULL DEFAULT '{"hareket_kisitli": 50.0, "standart": 75.0}'::jsonb,
  thresholds_config JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Var olan kurulumlarda idempotent sütun yükseltmesi
ALTER TABLE routing.campus_graph_meta
  ADD COLUMN IF NOT EXISTS max_snap_distance_m DOUBLE PRECISION NOT NULL DEFAULT 100.0,
  ADD COLUMN IF NOT EXISTS same_location_tolerance_m DOUBLE PRECISION NOT NULL DEFAULT 1.0,
  ADD COLUMN IF NOT EXISTS profile_speeds_m_per_min JSONB NOT NULL DEFAULT '{"hareket_kisitli": 50.0, "standart": 75.0}'::jsonb,
  ADD COLUMN IF NOT EXISTS thresholds_config JSONB NOT NULL DEFAULT '{}'::jsonb;

-- RLS açık (istemci doğrudan routing tablolarına yazamaz; yalnızca SECURITY DEFINER RPC kullanır)
ALTER TABLE routing.osm_import_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE routing.raw_edges ENABLE ROW LEVEL SECURITY;
ALTER TABLE routing.outdoor_nodes ENABLE ROW LEVEL SECURITY;
ALTER TABLE routing.outdoor_edges ENABLE ROW LEVEL SECURITY;
ALTER TABLE routing.campus_graph_meta ENABLE ROW LEVEL SECURITY;
