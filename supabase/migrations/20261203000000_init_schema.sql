-- T-49: Sumru başlangıç veritabanı şeması (KTÜ tek kampüs, PostGIS + pgRouting)

-- 1. Eklentiler ve şema ayrımı
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgrouting WITH SCHEMA extensions;

-- Burak'ın OSM + pgRouting tabloları için ayrı şema (public ile çakışmaz)
CREATE SCHEMA IF NOT EXISTS routing;
COMMENT ON SCHEMA routing IS 'KTU yaya agi (OSM ham/temiz tablolar ve pgRouting fonksiyonlari)';

-- updated_at sütununu otomatik güncelleyen yardımcı fonksiyon
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$;

-- 2. Kampüs (tek kampüs; sınır ve koordinatlar seed.sql ile yüklenir)
CREATE TABLE public.campuses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  boundary extensions.geometry(Polygon, 4326) NOT NULL,
  center extensions.geometry(Point, 4326) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Kullanıcı profilleri ve roller (e-posta alan adı kısıtı yok; tek kampüs moderatörü)
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT,
  role TEXT NOT NULL DEFAULT 'user'
    CHECK (role IN ('user', 'moderator')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. Binalar
CREATE TABLE public.buildings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  code TEXT UNIQUE,
  footprint extensions.geometry(Polygon, 4326),
  centroid extensions.geometry(Point, 4326) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. Bina girişleri (ana giriş ve erişilebilir giriş ayrı tutulur)
CREATE TABLE public.building_entrances (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  building_id UUID NOT NULL REFERENCES public.buildings(id) ON DELETE CASCADE,
  label TEXT NOT NULL,
  location extensions.geometry(Point, 4326) NOT NULL,
  is_main BOOLEAN NOT NULL DEFAULT FALSE,
  is_accessible BOOLEAN NOT NULL DEFAULT FALSE,
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Hedef noktalar (POI: fakülte, kütüphane, yemekhane, kantin, durak, sosyal alan)
CREATE TABLE public.pois (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE RESTRICT,
  building_id UUID REFERENCES public.buildings(id) ON DELETE SET NULL,
  default_entrance_id UUID REFERENCES public.building_entrances(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  category TEXT NOT NULL
    CHECK (category IN (
      'academic',
      'administrative',
      'library',
      'dining',
      'social',
      'health',
      'sports',
      'transit',
      'parking',
      'other'
    )),
  location extensions.geometry(Point, 4326) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. Erişilebilirlik noktaları (4 tür; US-04 gereği açıklama zorunlu ve boş olamaz)
CREATE TABLE public.accessibility_points (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  campus_id UUID NOT NULL REFERENCES public.campuses(id) ON DELETE RESTRICT,
  type TEXT NOT NULL
    CHECK (type IN ('ramp', 'elevator', 'accessible_wc', 'accessible_parking')),
  location extensions.geometry(Point, 4326) NOT NULL,
  description TEXT NOT NULL
    CHECK (length(btrim(description)) > 0),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  slope_pct NUMERIC(5, 2)
    CHECK (slope_pct IS NULL OR (slope_pct >= 0 AND slope_pct <= 100)),
  width_cm NUMERIC(6, 2)
    CHECK (width_cm IS NULL OR width_cm > 0),
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 8. Nokta fotoğrafları (dosya Supabase Storage'da, yol bu tabloda)
CREATE TABLE public.point_photos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.accessibility_points(id) ON DELETE CASCADE,
  storage_path TEXT NOT NULL,
  uploaded_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 9. Doğrulama oyları (3 onay iş mantığı Dönem 2'de; tekil oy kısıtı şimdiden hazır)
CREATE TABLE public.verifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.accessibility_points(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  vote TEXT NOT NULL
    CHECK (vote IN ('approve', 'reject')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT verifications_unique_user_point UNIQUE (point_id, user_id)
);

-- 10. Mekânsal (GIST) ve sorgu indeksleri
CREATE INDEX idx_campuses_boundary ON public.campuses USING GIST (boundary);
CREATE INDEX idx_buildings_centroid ON public.buildings USING GIST (centroid);
CREATE INDEX idx_building_entrances_location ON public.building_entrances USING GIST (location);
CREATE INDEX idx_building_entrances_building_id ON public.building_entrances (building_id);
CREATE INDEX idx_pois_location ON public.pois USING GIST (location);
CREATE INDEX idx_pois_category ON public.pois (category);
CREATE INDEX idx_accessibility_points_location ON public.accessibility_points USING GIST (location);
CREATE INDEX idx_accessibility_points_type_status ON public.accessibility_points (type, status);
CREATE INDEX idx_point_photos_point_id ON public.point_photos (point_id);
CREATE INDEX idx_verifications_point_id ON public.verifications (point_id);

-- 11. updated_at tetikleyicileri
CREATE TRIGGER trg_campuses_updated_at
  BEFORE UPDATE ON public.campuses
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_buildings_updated_at
  BEFORE UPDATE ON public.buildings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_building_entrances_updated_at
  BEFORE UPDATE ON public.building_entrances
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_pois_updated_at
  BEFORE UPDATE ON public.pois
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_accessibility_points_updated_at
  BEFORE UPDATE ON public.accessibility_points
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 12. Güvenlik: RLS açık başlar, erişim politikaları T-53 kartında eklenecek
ALTER TABLE public.campuses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.buildings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.building_entrances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pois ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.accessibility_points ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.point_photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.verifications ENABLE ROW LEVEL SECURITY;