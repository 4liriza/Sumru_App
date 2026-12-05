-- T-53: Şema tamamlama (Auth -> profiles tetikleyicisi) + Row Level Security kuralları

-- 1. Tablo izinleri (API erişimi için güvence)
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT ON
  public.campuses,
  public.buildings,
  public.building_entrances,
  public.pois,
  public.accessibility_points,
  public.point_photos,
  public.verifications
TO anon, authenticated;

GRANT SELECT, UPDATE ON public.profiles TO authenticated;
GRANT INSERT, UPDATE, DELETE ON
  public.campuses,
  public.buildings,
  public.building_entrances,
  public.pois,
  public.accessibility_points,
  public.point_photos,
  public.verifications
TO authenticated;

-- 2. Yeni Auth kullanıcısı oluştuğunda otomatik profiles kaydı açan tetikleyici
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, display_name, role)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data ->> 'display_name', split_part(NEW.email, '@', 1)),
    'user'
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 3. RLS içinde sonsuz döngüye girmemek için rol yardımcı fonksiyonları
CREATE OR REPLACE FUNCTION public.is_moderator()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'moderator'
  );
$$;

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role
  FROM public.profiles
  WHERE id = auth.uid();
$$;

-- ============================================================
-- 4. RLS POLİTİKALARI
-- ============================================================

-- 4.1 campuses: herkes okur, yalnızca moderatör yazar
CREATE POLICY "campuses_select_public"
  ON public.campuses FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "campuses_write_moderator"
  ON public.campuses FOR ALL
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- 4.2 buildings: herkes okur, yalnızca moderatör yazar
CREATE POLICY "buildings_select_public"
  ON public.buildings FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "buildings_write_moderator"
  ON public.buildings FOR ALL
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- 4.3 building_entrances: herkes okur, yalnızca moderatör yazar
CREATE POLICY "building_entrances_select_public"
  ON public.building_entrances FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "building_entrances_write_moderator"
  ON public.building_entrances FOR ALL
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- 4.4 pois: herkes okur, yalnızca moderatör yazar
CREATE POLICY "pois_select_public"
  ON public.pois FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "pois_write_moderator"
  ON public.pois FOR ALL
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- 4.5 profiles: kullanıcı yalnızca kendi profilini görür/günceller (rolünü değiştiremez)
CREATE POLICY "profiles_select_own_or_moderator"
  ON public.profiles FOR SELECT
  TO authenticated
  USING (id = auth.uid() OR public.is_moderator());

CREATE POLICY "profiles_update_own_keep_role"
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid() AND role = public.current_user_role());

CREATE POLICY "profiles_update_moderator"
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- 4.6 accessibility_points:
-- Okuma: herkes pending/approved görür; rejected yalnızca ekleyen veya moderatöre görünür
CREATE POLICY "points_select_public_or_owner_or_mod"
  ON public.accessibility_points FOR SELECT
  TO anon, authenticated
  USING (
    status IN ('pending', 'approved')
    OR created_by = auth.uid()
    OR public.is_moderator()
  );

-- Ekleme: normal kullanıcı yalnızca kendi adına ve 'pending' olarak ekleyebilir
CREATE POLICY "points_insert_authenticated"
  ON public.accessibility_points FOR INSERT
  TO authenticated
  WITH CHECK (
    created_by = auth.uid()
    AND (status = 'pending' OR public.is_moderator())
  );

-- Güncelleme: kullanıcı yalnızca kendi pending noktasını düzenler (status değiştiremez)
CREATE POLICY "points_update_own_pending"
  ON public.accessibility_points FOR UPDATE
  TO authenticated
  USING (created_by = auth.uid() AND status = 'pending')
  WITH CHECK (created_by = auth.uid() AND status = 'pending');

-- Moderatör tüm noktaları güncelleyebilir (onayla/reddet dahil)
CREATE POLICY "points_update_moderator"
  ON public.accessibility_points FOR UPDATE
  TO authenticated
  USING (public.is_moderator())
  WITH CHECK (public.is_moderator());

-- Silme: kendi pending kaydı veya moderatör
CREATE POLICY "points_delete_own_pending_or_mod"
  ON public.accessibility_points FOR DELETE
  TO authenticated
  USING (
    (created_by = auth.uid() AND status = 'pending')
    OR public.is_moderator()
  );

-- 4.7 point_photos:
CREATE POLICY "photos_select_visible_points"
  ON public.point_photos FOR SELECT
  TO anon, authenticated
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

CREATE POLICY "photos_insert_authenticated"
  ON public.point_photos FOR INSERT
  TO authenticated
  WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND (p.created_by = auth.uid() OR public.is_moderator())
    )
  );

CREATE POLICY "photos_delete_own_or_mod"
  ON public.point_photos FOR DELETE
  TO authenticated
  USING (uploaded_by = auth.uid() OR public.is_moderator());

-- 4.8 verifications (doğrulama oyları):
CREATE POLICY "verifications_select_public"
  ON public.verifications FOR SELECT
  TO anon, authenticated
  USING (true);

-- Kullanıcı kendi eklediği noktaya oy veremez
CREATE POLICY "verifications_insert_not_own_point"
  ON public.verifications FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND NOT EXISTS (
      SELECT 1
      FROM public.accessibility_points p
      WHERE p.id = point_id
        AND p.created_by = auth.uid()
    )
  );

CREATE POLICY "verifications_update_own"
  ON public.verifications FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "verifications_delete_own_or_mod"
  ON public.verifications FOR DELETE
  TO authenticated
  USING (user_id = auth.uid() OR public.is_moderator());