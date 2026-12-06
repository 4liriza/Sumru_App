-- T-55 + Güvenlik/İnceleme Düzeltmeleri:
-- 1) lat/lng generated sütunları
-- 2) points_in_bbox ve get_point_detail RPC fonksiyonları
-- 4) point-photos Storage bucket'ı ve storage.objects politikaları
-- 5) verifications UPDATE güvenlik düzeltmesi (point_id/user_id değiştirilemez)
-- 6) Kampüs sınırı içinde olma (ST_Covers) kontrol tetikleyicisi
-- 10) set_updated_at() için SET search_path = public
-- 11) anon için is_moderator() ve current_user_role() çağrısının kapatılması

-- ============================================================
-- 1. KOORDİNAT OKUMA (GENERATED STORED SÜTUNLAR)
-- ============================================================
ALTER TABLE public.accessibility_points
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_Y(location)) STORED,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_X(location)) STORED;

ALTER TABLE public.pois
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_Y(location)) STORED,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_X(location)) STORED;

ALTER TABLE public.building_entrances
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_Y(location)) STORED,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_X(location)) STORED;

ALTER TABLE public.buildings
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_Y(centroid)) STORED,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION GENERATED ALWAYS AS (extensions.ST_X(centroid)) STORED;

-- ============================================================
-- 2. T-55 SORGULARI: GÖRÜNEN ALAN (BBOX) VE NOKTA DETAYI RPC
-- ============================================================
CREATE OR REPLACE FUNCTION public.points_in_bbox(
  min_lng DOUBLE PRECISION,
  min_lat DOUBLE PRECISION,
  max_lng DOUBLE PRECISION,
  max_lat DOUBLE PRECISION,
  point_types TEXT[] DEFAULT NULL
)
RETURNS TABLE (
  id UUID,
  campus_id UUID,
  type TEXT,
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  description TEXT,
  status TEXT,
  slope_pct NUMERIC(5, 2),
  width_cm NUMERIC(6, 2),
  photo_count BIGINT,
  created_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
  SELECT
    p.id,
    p.campus_id,
    p.type,
    p.lat,
    p.lng,
    p.description,
    p.status,
    p.slope_pct,
    p.width_cm,
    (
      SELECT count(*)
      FROM public.point_photos ph
      WHERE ph.point_id = p.id
    ) AS photo_count,
    p.created_at,
    p.updated_at
  FROM public.accessibility_points p
  WHERE p.location && extensions.ST_MakeEnvelope(min_lng, min_lat, max_lng, max_lat, 4326)
    AND (point_types IS NULL OR p.type = ANY(point_types))
  ORDER BY p.created_at DESC;
$$;

REVOKE ALL ON FUNCTION public.points_in_bbox(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.points_in_bbox(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT[]) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_point_detail(p_point_id UUID)
RETURNS TABLE (
  id UUID,
  campus_id UUID,
  type TEXT,
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  description TEXT,
  status TEXT,
  slope_pct NUMERIC(5, 2),
  width_cm NUMERIC(6, 2),
  created_by UUID,
  created_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ,
  photos JSONB,
  approve_count BIGINT,
  reject_count BIGINT
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
  SELECT
    p.id,
    p.campus_id,
    p.type,
    p.lat,
    p.lng,
    p.description,
    p.status,
    p.slope_pct,
    p.width_cm,
    p.created_by,
    p.created_at,
    p.updated_at,
    COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'id', ph.id,
            'storage_path', ph.storage_path,
            'created_at', ph.created_at
          )
          ORDER BY ph.created_at ASC
        )
        FROM public.point_photos ph
        WHERE ph.point_id = p.id
      ),
      '[]'::jsonb
    ) AS photos,
    (
      SELECT count(*)
      FROM public.verifications v
      WHERE v.point_id = p.id AND v.vote = 'approve'
    ) AS approve_count,
    (
      SELECT count(*)
      FROM public.verifications v
      WHERE v.point_id = p.id AND v.vote = 'reject'
    ) AS reject_count
  FROM public.accessibility_points p
  WHERE p.id = p_point_id;
$$;

REVOKE ALL ON FUNCTION public.get_point_detail(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_point_detail(UUID) TO anon, authenticated;

-- ============================================================
-- 4. FOTOĞRAF DEPOLAMA (SUPABASE STORAGE BUCKET + RLS)
-- Yol kuralı: {user_id}/{point_id}/{dosya_adi}.jpg
-- ============================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'point-photos',
  'point-photos',
  true,
  5242880, -- 5 MB
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "point_photos_storage_select_public" ON storage.objects;
CREATE POLICY "point_photos_storage_select_public"
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'point-photos');

DROP POLICY IF EXISTS "point_photos_storage_insert_own_folder" ON storage.objects;
CREATE POLICY "point_photos_storage_insert_own_folder"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'point-photos'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "point_photos_storage_update_own_or_mod" ON storage.objects;
CREATE POLICY "point_photos_storage_update_own_or_mod"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'point-photos'
    AND ((storage.foldername(name))[1] = auth.uid()::text OR public.is_moderator())
  )
  WITH CHECK (
    bucket_id = 'point-photos'
    AND ((storage.foldername(name))[1] = auth.uid()::text OR public.is_moderator())
  );

DROP POLICY IF EXISTS "point_photos_storage_delete_own_or_mod" ON storage.objects;
CREATE POLICY "point_photos_storage_delete_own_or_mod"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'point-photos'
    AND ((storage.foldername(name))[1] = auth.uid()::text OR public.is_moderator())
  );

-- ============================================================
-- 5. VERIFICATIONS UPDATE GÜVENLİK AÇIĞININ KAPATILMASI
-- ============================================================
DROP POLICY IF EXISTS "verifications_update_own" ON public.verifications;
CREATE POLICY "verifications_update_own"
  ON public.verifications FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (
    user_id = auth.uid()
    AND NOT EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND p.created_by = auth.uid()
    )
  );

CREATE OR REPLACE FUNCTION public.prevent_verification_target_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.point_id IS DISTINCT FROM OLD.point_id
     OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'Doğrulama oyunda point_id ve user_id değiştirilemez'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_verifications_immutable_refs ON public.verifications;
CREATE TRIGGER trg_verifications_immutable_refs
  BEFORE UPDATE ON public.verifications
  FOR EACH ROW EXECUTE FUNCTION public.prevent_verification_target_change();

-- ============================================================
-- 6. KAMPÜS SINIRI İÇİNDE OLMA KONTROLÜ (ST_Covers)
-- ============================================================
CREATE OR REPLACE FUNCTION public.enforce_point_within_campus()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, extensions
AS $$
DECLARE
  v_inside BOOLEAN;
BEGIN
  SELECT extensions.ST_Covers(c.boundary, NEW.location)
  INTO v_inside
  FROM public.campuses c
  WHERE c.id = NEW.campus_id;

  IF NOT COALESCE(v_inside, FALSE) THEN
    RAISE EXCEPTION 'Nokta konumu seçilen kampüs sınırının dışında'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_accessibility_points_within_campus ON public.accessibility_points;
CREATE TRIGGER trg_accessibility_points_within_campus
  BEFORE INSERT OR UPDATE OF location, campus_id ON public.accessibility_points
  FOR EACH ROW EXECUTE FUNCTION public.enforce_point_within_campus();

-- ============================================================
-- 10. set_updated_at() LINTER DÜZELTMESİ (search_path)
-- ============================================================
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$;

-- ============================================================
-- 11. anon ROLÜNDEN is_moderator() ve current_user_role() ERİŞİMİNİ KALDIRMA
-- Önce anon SELECT politikalarını is_moderator() çağırmayacak şekilde ayırıyoruz.
-- ============================================================
DROP POLICY IF EXISTS "points_select_public_or_owner_or_mod" ON public.accessibility_points;

CREATE POLICY "points_select_anon"
  ON public.accessibility_points FOR SELECT
  TO anon
  USING (status IN ('pending', 'approved'));

CREATE POLICY "points_select_authenticated"
  ON public.accessibility_points FOR SELECT
  TO authenticated
  USING (
    status IN ('pending', 'approved')
    OR created_by = auth.uid()
    OR public.is_moderator()
  );

DROP POLICY IF EXISTS "photos_select_visible_points" ON public.point_photos;

CREATE POLICY "photos_select_anon"
  ON public.point_photos FOR SELECT
  TO anon
  USING (
    EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND p.status IN ('pending', 'approved')
    )
  );

CREATE POLICY "photos_select_authenticated"
  ON public.point_photos FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND (
          p.status IN ('pending', 'approved')
          OR p.created_by = auth.uid()
          OR public.is_moderator()
        )
    )
  );

REVOKE ALL ON FUNCTION public.is_moderator() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_moderator() TO authenticated;

REVOKE ALL ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated;