-- T-53: Row Level Security (RLS) ve Auth profil tetikleyicisi dogrulama testleri
-- Calistirma: Supabase SQL Editor veya psql uzerinden calistirilir.
-- Tum islemler ROLLBACK ile geri alinir; veritabaninda test verisi birakmaz.

BEGIN;

DO $$
DECLARE
  v_campus_id UUID;
  v_user_a UUID := '11111111-1111-1111-1111-111111111111';
  v_user_b UUID := '22222222-2222-2222-2222-222222222222';
  v_mod    UUID := '33333333-3333-3333-3333-333333333333';
  v_point_pending  UUID;
  v_point_rejected UUID;
  v_count INTEGER;
  v_rows  INTEGER;
  v_role  TEXT;
  v_blocked BOOLEAN;
BEGIN
  -- 0. Kampus hazirligi (seed calistiysa mevcutu kullan, yoksa gecici olustur)
  SELECT id INTO v_campus_id FROM public.campuses WHERE slug = 'ktu-kanuni' LIMIT 1;
  IF v_campus_id IS NULL THEN
    INSERT INTO public.campuses (slug, name, boundary, center)
    VALUES (
      'test-campus',
      'Test Kampusu',
      extensions.ST_GeomFromText('POLYGON((39.76 40.99, 39.78 40.99, 39.78 41.00, 39.76 41.00, 39.76 40.99))', 4326),
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.77, 40.995), 4326)
    )
    RETURNING id INTO v_campus_id;
  END IF;

  -- 1. Test kullanicilari + Auth -> profiles tetikleyici testi
  INSERT INTO auth.users (id, email)
  VALUES
    (v_user_a, 'user_a@test.local'),
    (v_user_b, 'user_b@test.local'),
    (v_mod,    'mod@test.local');

  SELECT role INTO v_role FROM public.profiles WHERE id = v_user_a;
  IF v_role IS DISTINCT FROM 'user' THEN
    RAISE EXCEPTION 'FAIL [1]: on_auth_user_created tetikleyicisi user rolu olusturmadi';
  END IF;

  UPDATE public.profiles SET role = 'moderator' WHERE id = v_mod;

  -- On veri: 1 pending, 1 rejected nokta
  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'ramp',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.771, 40.995), 4326),
    'Seed pending rampa', 'pending', v_user_a
  )
  RETURNING id INTO v_point_pending;

  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'elevator',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.772, 40.996), 4326),
    'Reddedilen asansor', 'rejected', v_user_a
  )
  RETURNING id INTO v_point_rejected;

  -- ==========================================================
  -- 2. GIRIS YAPMAMIS (anon) TESTLERI
  -- ==========================================================
  SET LOCAL ROLE anon;

  -- 2a. Kampus ve pending noktayi okuyabilmeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_pending;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [2a]: anon pending noktayi okuyamadi';
  END IF;

  -- 2b. Reddedilen noktayi gormemeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2b]: anon rejected noktayi gorebiliyor';
  END IF;

  -- 2c. Nokta ekleyememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.accessibility_points (campus_id, type, location, description, status)
    VALUES (
      v_campus_id, 'ramp',
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.771, 40.995), 4326),
      'Anon yetkisiz ekleme', 'pending'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [2c]: anon nokta ekleyebildi';
  END IF;

  RESET ROLE;

  -- ==========================================================
  -- 3. NORMAL KULLANICI (user_a) TESTLERI
  -- ==========================================================
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_a, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);

  -- 3a. Kendi adina pending nokta ekleyebilmeli
  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'accessible_wc',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.773, 40.995), 4326),
    'Kutuphane giris kat engelli WC', 'pending', v_user_a
  );

  -- 3b. Dogrudan approved nokta ekleyememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
    VALUES (
      v_campus_id, 'accessible_parking',
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.773, 40.995), 4326),
      'Yetkisiz onayli nokta', 'approved', v_user_a
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3b]: normal kullanici dogrudan approved nokta ekleyebildi';
  END IF;

  -- 3c. Kendi rolunu moderator yapamamali
  v_blocked := FALSE;
  BEGIN
    UPDATE public.profiles SET role = 'moderator' WHERE id = v_user_a;
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3c]: normal kullanici rolunu moderator yapabildi';
  END IF;

  -- 3d. Kendi noktasina dogrulama oyu verememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.verifications (point_id, user_id, vote)
    VALUES (v_point_pending, v_user_a, 'approve');
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3d]: kullanici kendi noktasina oy verebildi';
  END IF;

  -- 3e. Kendi pending noktasinin durumunu approved yapamamali
  v_blocked := FALSE;
  BEGIN
    UPDATE public.accessibility_points SET status = 'approved' WHERE id = v_point_pending;
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3e]: normal kullanici kendi noktasini onaylayabildi';
  END IF;

  -- ==========================================================
  -- 4. BASKA NORMAL KULLANICI (user_b) TESTLERI
  -- ==========================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_b, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);

  -- 4a. Baskasinin pending noktasina oy verebilmeli
  INSERT INTO public.verifications (point_id, user_id, vote)
  VALUES (v_point_pending, v_user_b, 'approve');

  -- 4b. Baskasinin noktasini guncelleyememeli (0 satir etkilenmeli)
  UPDATE public.accessibility_points
  SET description = 'Yetkisiz degisiklik'
  WHERE id = v_point_pending;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 0 THEN
    RAISE EXCEPTION 'FAIL [4b]: user_b baskasinin noktasini guncelleyebildi';
  END IF;

  -- ==========================================================
  -- 5. MODERATOR TESTLERI
  -- ==========================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_mod, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_mod::text, true);

  -- 5a. Reddedilen noktayi gorebilmeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [5a]: moderator rejected noktayi goremedi';
  END IF;

  -- 5b. Pending noktayi onaylayabilmeli
  UPDATE public.accessibility_points
  SET status = 'approved'
  WHERE id = v_point_pending;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'FAIL [5b]: moderator noktayi onaylayamadi';
  END IF;

  RESET ROLE;
  RAISE NOTICE 'PASS: Tum RLS ve tetikleyici testleri basariyla gecti.';
END $$;

ROLLBACK;