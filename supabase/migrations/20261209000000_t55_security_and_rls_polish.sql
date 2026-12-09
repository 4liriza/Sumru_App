-- T-55: Güvenlik ve RLS performans sertleştirmesi (Supabase Security & Performance Advisor)
-- 1) handle_new_user() trigger fonksiyonunun anon/authenticated RPC çağrısına kapatılması
-- 2) public ve storage.objects RLS politikalarında (select auth.uid()) initplan optimizasyonu
-- 3) Aynı rol + aksiyon için çakışan permissive RLS politikalarının birleştirilmesi / ayrıştırılması
-- 4) RLS ve FK sorgularında kullanılan sütunlar için kapsayıcı B-tree indeksleri

-- ============================================================
-- 1. TRIGGER FONKSİYONU RPC ERİŞİMİNİ KAPATMA
-- ============================================================
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- ============================================================
-- 2. PUBLIC TABLOLARDA RLS INITPLAN & POLİTİKA OPTİMİZASYONU
-- ============================================================

-- 2.1 campuses: SELECT (public) ile INSERT/UPDATE/DELETE (moderator) ayrı tutulur
DROP POLICY IF EXISTS "campuses_write_moderator" ON public.campuses;

CREATE POLICY "campuses_insert_moderator"
  ON public.campuses FOR INSERT
  TO authenticated
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "campuses_update_moderator"
  ON public.campuses FOR UPDATE
  TO authenticated
  USING ((select public.is_moderator()))
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "campuses_delete_moderator"
  ON public.campuses FOR DELETE
  TO authenticated
  USING ((select public.is_moderator()));

-- 2.2 buildings
DROP POLICY IF EXISTS "buildings_write_moderator" ON public.buildings;

CREATE POLICY "buildings_insert_moderator"
  ON public.buildings FOR INSERT
  TO authenticated
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "buildings_update_moderator"
  ON public.buildings FOR UPDATE
  TO authenticated
  USING ((select public.is_moderator()))
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "buildings_delete_moderator"
  ON public.buildings FOR DELETE
  TO authenticated
  USING ((select public.is_moderator()));

-- 2.3 building_entrances
DROP POLICY IF EXISTS "building_entrances_write_moderator" ON public.building_entrances;

CREATE POLICY "building_entrances_insert_moderator"
  ON public.building_entrances FOR INSERT
  TO authenticated
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "building_entrances_update_moderator"
  ON public.building_entrances FOR UPDATE
  TO authenticated
  USING ((select public.is_moderator()))
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "building_entrances_delete_moderator"
  ON public.building_entrances FOR DELETE
  TO authenticated
  USING ((select public.is_moderator()));

-- 2.4 pois
DROP POLICY IF EXISTS "pois_write_moderator" ON public.pois;

CREATE POLICY "pois_insert_moderator"
  ON public.pois FOR INSERT
  TO authenticated
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "pois_update_moderator"
  ON public.pois FOR UPDATE
  TO authenticated
  USING ((select public.is_moderator()))
  WITH CHECK ((select public.is_moderator()));

CREATE POLICY "pois_delete_moderator"
  ON public.pois FOR DELETE
  TO authenticated
  USING ((select public.is_moderator()));

-- 2.5 profiles
DROP POLICY IF EXISTS "profiles_select_own_or_moderator" ON public.profiles;
CREATE POLICY "profiles_select_own_or_moderator"
  ON public.profiles FOR SELECT
  TO authenticated
  USING (
    id = (select auth.uid())
    OR (select public.is_moderator())
  );

DROP POLICY IF EXISTS "profiles_update_own_keep_role" ON public.profiles;
DROP POLICY IF EXISTS "profiles_update_moderator" ON public.profiles;
CREATE POLICY "profiles_update_own_or_moderator"
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (
    id = (select auth.uid())
    OR (select public.is_moderator())
  )
  WITH CHECK (
    (id = (select auth.uid()) AND role = (select public.current_user_role()))
    OR (select public.is_moderator())
  );

-- 2.6 accessibility_points
DROP POLICY IF EXISTS "points_select_authenticated" ON public.accessibility_points;
CREATE POLICY "points_select_authenticated"
  ON public.accessibility_points FOR SELECT
  TO authenticated
  USING (
    status IN ('pending', 'approved')
    OR created_by = (select auth.uid())
    OR (select public.is_moderator())
  );

DROP POLICY IF EXISTS "points_insert_authenticated" ON public.accessibility_points;
CREATE POLICY "points_insert_authenticated"
  ON public.accessibility_points FOR INSERT
  TO authenticated
  WITH CHECK (
    created_by = (select auth.uid())
    AND (status = 'pending' OR (select public.is_moderator()))
  );

DROP POLICY IF EXISTS "points_update_own_pending" ON public.accessibility_points;
DROP POLICY IF EXISTS "points_update_moderator" ON public.accessibility_points;
CREATE POLICY "points_update_own_pending_or_mod"
  ON public.accessibility_points FOR UPDATE
  TO authenticated
  USING (
    (created_by = (select auth.uid()) AND status = 'pending')
    OR (select public.is_moderator())
  )
  WITH CHECK (
    (created_by = (select auth.uid()) AND status = 'pending')
    OR (select public.is_moderator())
  );

DROP POLICY IF EXISTS "points_delete_own_pending_or_mod" ON public.accessibility_points;
CREATE POLICY "points_delete_own_pending_or_mod"
  ON public.accessibility_points FOR DELETE
  TO authenticated
  USING (
    (created_by = (select auth.uid()) AND status = 'pending')
    OR (select public.is_moderator())
  );

-- 2.7 point_photos
DROP POLICY IF EXISTS "photos_select_authenticated" ON public.point_photos;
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
          OR p.created_by = (select auth.uid())
          OR (select public.is_moderator())
        )
    )
  );

DROP POLICY IF EXISTS "photos_insert_authenticated" ON public.point_photos;
CREATE POLICY "photos_insert_authenticated"
  ON public.point_photos FOR INSERT
  TO authenticated
  WITH CHECK (
    uploaded_by = (select auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND (p.created_by = (select auth.uid()) OR (select public.is_moderator()))
    )
  );

DROP POLICY IF EXISTS "photos_delete_own_or_mod" ON public.point_photos;
CREATE POLICY "photos_delete_own_or_mod"
  ON public.point_photos FOR DELETE
  TO authenticated
  USING (
    uploaded_by = (select auth.uid())
    OR (select public.is_moderator())
  );

-- 2.8 verifications
DROP POLICY IF EXISTS "verifications_insert_not_own_point" ON public.verifications;
CREATE POLICY "verifications_insert_not_own_point"
  ON public.verifications FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = (select auth.uid())
    AND NOT EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND p.created_by = (select auth.uid())
    )
  );

DROP POLICY IF EXISTS "verifications_update_own" ON public.verifications;
CREATE POLICY "verifications_update_own"
  ON public.verifications FOR UPDATE
  TO authenticated
  USING (user_id = (select auth.uid()))
  WITH CHECK (
    user_id = (select auth.uid())
    AND NOT EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND p.created_by = (select auth.uid())
    )
  );

DROP POLICY IF EXISTS "verifications_delete_own_or_mod" ON public.verifications;
CREATE POLICY "verifications_delete_own_or_mod"
  ON public.verifications FOR DELETE
  TO authenticated
  USING (
    user_id = (select auth.uid())
    OR (select public.is_moderator())
  );

-- ============================================================
-- 3. STORAGE (point-photos) RLS INITPLAN OPTİMİZASYONU
-- ============================================================
DROP POLICY IF EXISTS "point_photos_storage_insert_own_folder" ON storage.objects;
CREATE POLICY "point_photos_storage_insert_own_folder"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'point-photos'
    AND (storage.foldername(name))[1] = (select auth.uid())::text
  );

DROP POLICY IF EXISTS "point_photos_storage_update_own_or_mod" ON storage.objects;
CREATE POLICY "point_photos_storage_update_own_or_mod"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'point-photos'
    AND (
      (storage.foldername(name))[1] = (select auth.uid())::text
      OR (select public.is_moderator())
    )
  )
  WITH CHECK (
    bucket_id = 'point-photos'
    AND (
      (storage.foldername(name))[1] = (select auth.uid())::text
      OR (select public.is_moderator())
    )
  );

DROP POLICY IF EXISTS "point_photos_storage_delete_own_or_mod" ON storage.objects;
CREATE POLICY "point_photos_storage_delete_own_or_mod"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'point-photos'
    AND (
      (storage.foldername(name))[1] = (select auth.uid())::text
      OR (select public.is_moderator())
    )
  );

-- ============================================================
-- 4. KAPSAYICI FK / RLS İNDEKSLERİ
-- ============================================================
CREATE INDEX IF NOT EXISTS idx_buildings_campus_id ON public.buildings (campus_id);
CREATE INDEX IF NOT EXISTS idx_pois_campus_id ON public.pois (campus_id);
CREATE INDEX IF NOT EXISTS idx_pois_building_id ON public.pois (building_id);
CREATE INDEX IF NOT EXISTS idx_pois_default_entrance_id ON public.pois (default_entrance_id);
CREATE INDEX IF NOT EXISTS idx_accessibility_points_campus_id ON public.accessibility_points (campus_id);
CREATE INDEX IF NOT EXISTS idx_accessibility_points_created_by ON public.accessibility_points (created_by);
CREATE INDEX IF NOT EXISTS idx_point_photos_uploaded_by ON public.point_photos (uploaded_by);
CREATE INDEX IF NOT EXISTS idx_verifications_user_id ON public.verifications (user_id);
