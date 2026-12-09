-- T-53 & T-55: RLS, Auth tetikleyicisi, Storage/Fotoğraf, Kampüs sınırı, BBOX ve Nokta Detayı testleri
-- Tüm işlemler ROLLBACK ile geri alınır; veritabanında kalıcı test verisi bırakmaz.

BEGIN;

DO $$
DECLARE
  v_campus_id UUID;
  v_user_a UUID := '11111111-1111-1111-1111-111111111111';
  v_user_b UUID := '22222222-2222-2222-2222-222222222222';
  v_mod    UUID := '33333333-3333-3333-3333-333333333333';
  v_point_pending  UUID;
  v_point_rejected UUID;
  v_point_user_b   UUID;
  v_count INTEGER;
  v_rows  INTEGER;
  v_role  TEXT;
  v_lat   DOUBLE PRECISION;
  v_lng   DOUBLE PRECISION;
  v_blocked BOOLEAN;
  v_detail RECORD;
  v_bucket RECORD;
  v_storage_path_a TEXT;
  v_storage_path_b TEXT;
BEGIN
  -- 0. Kampüs hazırlığı
  SELECT id INTO v_campus_id FROM public.campuses WHERE slug = 'ktu-kanuni' LIMIT 1;
  IF v_campus_id IS NULL THEN
    INSERT INTO public.campuses (slug, name, boundary, center)
    VALUES (
      'test-campus',
      'Test Kampüsü',
      extensions.ST_GeomFromText('POLYGON((39.76 40.99, 39.78 40.99, 39.78 41.00, 39.76 41.00, 39.76 40.99))', 4326),
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.77, 40.995), 4326)
    )
    RETURNING id INTO v_campus_id;
  END IF;

  -- 1. Test kullanıcıları + Auth -> profiles tetikleyici testi
  INSERT INTO auth.users (id, email)
  VALUES
    (v_user_a, 'user_a@test.local'),
    (v_user_b, 'user_b@test.local'),
    (v_mod,    'mod@test.local');

  SELECT role INTO v_role FROM public.profiles WHERE id = v_user_a;
  IF v_role IS DISTINCT FROM 'user' THEN
    RAISE EXCEPTION 'FAIL [1]: on_auth_user_created tetikleyicisi user rolü oluşturmadı';
  END IF;

  UPDATE public.profiles SET role = 'moderator' WHERE id = v_mod;

  -- Ön veri: user_a'nın 1 pending, 1 rejected noktası + her birine 1 fotoğraf
  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'ramp',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.771, 40.995), 4326),
    'Seed pending rampa', 'pending', v_user_a
  )
  RETURNING id, lat, lng INTO v_point_pending, v_lat, v_lng;

  IF abs(v_lat - 40.995) > 0.0001 OR abs(v_lng - 39.771) > 0.0001 THEN
    RAISE EXCEPTION 'FAIL [1b]: lat/lng generated sütunları yanlış hesaplandı (%, %)', v_lat, v_lng;
  END IF;

  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'elevator',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.772, 40.996), 4326),
    'Reddedilen asansör', 'rejected', v_user_a
  )
  RETURNING id INTO v_point_rejected;

  INSERT INTO public.point_photos (point_id, storage_path, uploaded_by)
  VALUES
    (v_point_pending,  v_user_a::text || '/' || v_point_pending::text  || '/1.jpg', v_user_a),
    (v_point_rejected, v_user_a::text || '/' || v_point_rejected::text || '/2.jpg', v_user_a);

  -- 1c. point-photos Storage bucket ayarları ve handle_new_user() RPC yetki kontrolü
  PERFORM set_config('storage.allow_delete_query', 'true', true);

  SELECT id, public, file_size_limit, allowed_mime_types
  INTO v_bucket
  FROM storage.buckets
  WHERE id = 'point-photos';

  IF v_bucket.id IS NULL
     OR v_bucket.public IS DISTINCT FROM TRUE
     OR v_bucket.file_size_limit IS DISTINCT FROM 5242880
     OR NOT (v_bucket.allowed_mime_types @> ARRAY['image/jpeg', 'image/png', 'image/webp']) THEN
    RAISE EXCEPTION 'FAIL [1c]: point-photos Storage bucket yapılandırması beklenenle uyuşmuyor';
  END IF;

  IF has_function_privilege('anon', 'public.handle_new_user()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.handle_new_user()', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL [1d]: handle_new_user() fonksiyonu anon/authenticated tarafından çağrılabiliyor';
  END IF;

  v_storage_path_a := v_user_a::text || '/' || v_point_pending::text || '/storage_test.jpg';
  v_storage_path_b := v_user_b::text || '/' || v_point_pending::text || '/yetkisiz_klasor.jpg';

  -- ==========================================================
  -- 2. GİRİŞ YAPMAMIŞ (anon) TESTLERİ
  -- ==========================================================
  SET LOCAL ROLE anon;

  -- 2a. Pending noktayı ve fotoğrafını okuyabilmeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_pending;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [2a]: anon pending noktayı okuyamadı';
  END IF;

  SELECT count(*) INTO v_count FROM public.point_photos WHERE point_id = v_point_pending;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [2a-photo]: anon pending nokta fotoğrafını okuyamadı';
  END IF;

  -- 2b. Reddedilen noktayı ve fotoğrafını görmemeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2b]: anon rejected noktayı görebiliyor';
  END IF;

  SELECT count(*) INTO v_count FROM public.point_photos WHERE point_id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2b-photo]: anon rejected nokta fotoğrafını görebiliyor';
  END IF;

  -- 2c. points_in_bbox RPC'si anon ile çalışmalı ve rejected döndürmemeli
  SELECT count(*) INTO v_count
  FROM public.points_in_bbox(39.760, 40.985, 39.785, 41.005, ARRAY['ramp', 'elevator'])
  WHERE id = v_point_pending;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [2c-bbox]: points_in_bbox pending noktayı döndürmedi';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.points_in_bbox(39.760, 40.985, 39.785, 41.005)
  WHERE id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2c-bbox-rej]: points_in_bbox rejected noktayı sızdırdı';
  END IF;

  -- 2c-filtre & kutu dışı: tür filtresi eşleşmeyince ve bbox dışında 0 dönmeli
  SELECT count(*) INTO v_count
  FROM public.points_in_bbox(39.760, 40.985, 39.785, 41.005, ARRAY['elevator'])
  WHERE id = v_point_pending;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2c-bbox-type]: points_in_bbox tür filtresi rampayı dışlamadı';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.points_in_bbox(39.700, 40.900, 39.710, 40.910)
  WHERE id = v_point_pending;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2c-bbox-out]: points_in_bbox kutu dışındaki noktayı döndürdü';
  END IF;

  -- 2f. get_point_detail RPC'si anon ile pending noktayı fotoğraf ve oy sayılarıyla döndürmeli, rejected döndürmemeli
  SELECT * INTO v_detail FROM public.get_point_detail(v_point_pending);
  IF v_detail.id IS DISTINCT FROM v_point_pending
     OR v_detail.type IS DISTINCT FROM 'ramp'
     OR v_detail.status IS DISTINCT FROM 'pending'
     OR jsonb_array_length(v_detail.photos) <> 1
     OR v_detail.approve_count <> 0
     OR v_detail.reject_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2f-detail]: anon get_point_detail beklenen alanları döndürmedi';
  END IF;

  SELECT count(*) INTO v_count FROM public.get_point_detail(v_point_rejected);
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [2f-detail-rej]: anon get_point_detail rejected noktayı sızdırdı';
  END IF;

  -- 2d. Nokta ekleyememeli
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
    RAISE EXCEPTION 'FAIL [2d]: anon nokta ekleyebildi';
  END IF;

  -- 2e. anon is_moderator() ve current_user_role() çağıramamalı
  v_blocked := FALSE;
  BEGIN
    PERFORM public.is_moderator();
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [2e]: anon is_moderator() fonksiyonunu çağırabildi';
  END IF;

  RESET ROLE;

  -- ==========================================================
  -- 3. NORMAL KULLANICI (user_a) TESTLERİ
  -- ==========================================================
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_a, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);

  -- 3a. Kendi adına pending nokta ve fotoğraf ekleyebilmeli
  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'accessible_wc',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.773, 40.995), 4326),
    'Kütüphane giriş kat engelli WC', 'pending', v_user_a
  );

  INSERT INTO public.point_photos (point_id, storage_path, uploaded_by)
  VALUES (v_point_pending, v_user_a::text || '/' || v_point_pending::text || '/ek.jpg', v_user_a);

  -- 3b. Kendi rejected noktasını ve fotoğrafını görebilmeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [3b]: kullanıcı kendi rejected noktasını göremedi';
  END IF;

  SELECT count(*) INTO v_count FROM public.point_photos WHERE point_id = v_point_rejected;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [3b-photo]: kullanıcı kendi rejected noktasının fotoğrafını göremedi';
  END IF;

  -- 3c. Başkasının profilini görememeli
  SELECT count(*) INTO v_count FROM public.profiles WHERE id = v_user_b;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [3c]: kullanıcı başkasının profilini görebildi';
  END IF;

  -- 3d. Başkası adına nokta ekleyememeli (created_by = user_b)
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
    VALUES (
      v_campus_id, 'ramp',
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.773, 40.995), 4326),
      'Başkası adına yetkisiz ekleme', 'pending', v_user_b
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3d]: kullanıcı başkası adına nokta ekleyebildi';
  END IF;

  -- 3e. Başkası adına fotoğraf kaydı ekleyememeli (uploaded_by = user_b)
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.point_photos (point_id, storage_path, uploaded_by)
    VALUES (v_point_pending, v_user_b::text || '/sahte.jpg', v_user_b);
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3e]: kullanıcı başkası adına point_photos kaydı ekleyebildi';
  END IF;

  -- 3f. Kampüs sınırı dışına nokta ekleyememeli (ör. İstanbul koordinatı)
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
    VALUES (
      v_campus_id, 'ramp',
      extensions.ST_SetSRID(extensions.ST_MakePoint(29.000, 41.000), 4326),
      'Kampüs dışı nokta denemesi', 'pending', v_user_a
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3f]: kampüs sınırı dışına nokta eklenebildi';
  END IF;

  -- 3g. Doğrudan approved nokta ekleyememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
    VALUES (
      v_campus_id, 'accessible_parking',
      extensions.ST_SetSRID(extensions.ST_MakePoint(39.773, 40.995), 4326),
      'Yetkisiz onaylı nokta', 'approved', v_user_a
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3g]: normal kullanıcı doğrudan approved nokta ekleyebildi';
  END IF;

  -- 3h. Kendi rolünü moderator yapamamalı
  v_blocked := FALSE;
  BEGIN
    UPDATE public.profiles SET role = 'moderator' WHERE id = v_user_a;
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3h]: normal kullanıcı rolünü moderator yapabildi';
  END IF;

  -- 3i. Kendi noktasına doğrulama oyu verememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.verifications (point_id, user_id, vote)
    VALUES (v_point_pending, v_user_a, 'approve');
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3i]: kullanıcı kendi noktasına oy verebildi';
  END IF;

  -- 3j. Kendi pending noktasının durumunu approved yapamamalı
  v_blocked := FALSE;
  BEGIN
    UPDATE public.accessibility_points SET status = 'approved' WHERE id = v_point_pending;
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3j]: normal kullanıcı kendi noktasını onaylayabildi';
  END IF;

  -- 3k. Kendi rejected noktasını get_point_detail ile görebilmeli
  SELECT * INTO v_detail FROM public.get_point_detail(v_point_rejected);
  IF v_detail.id IS DISTINCT FROM v_point_rejected
     OR jsonb_array_length(v_detail.photos) <> 1 THEN
    RAISE EXCEPTION 'FAIL [3k]: kullanıcı kendi rejected noktasını get_point_detail ile göremedi';
  END IF;

  -- 3l. Storage (point-photos): kendi {user_id}/ klasörüne yazabilmeli, başkasının klasörüne yazamamalı
  INSERT INTO storage.objects (bucket_id, name, owner, owner_id)
  VALUES ('point-photos', v_storage_path_a, v_user_a, v_user_a::text);

  UPDATE storage.objects
  SET metadata = '{"cacheControl":"3600"}'::jsonb
  WHERE bucket_id = 'point-photos' AND name = v_storage_path_a;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'FAIL [3l-update]: kullanıcı kendi point-photos nesnesini güncelleyemedi';
  END IF;

  v_blocked := FALSE;
  BEGIN
    INSERT INTO storage.objects (bucket_id, name, owner, owner_id)
    VALUES ('point-photos', v_storage_path_b, v_user_a, v_user_a::text);
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [3l-other-folder]: user_a başka kullanıcının Storage klasörüne dosya ekleyebildi';
  END IF;

  -- ==========================================================
  -- 4. BAŞKA NORMAL KULLANICI (user_b) TESTLERİ
  -- ==========================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_b, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);

  -- 4a. Başkasının pending noktasına oy verebilmeli
  INSERT INTO public.verifications (point_id, user_id, vote)
  VALUES (v_point_pending, v_user_b, 'approve');

  -- 4b. Kendi noktasını ekleyip, verdiği oydaki point_id'yi kendi noktasına çevirememeli
  INSERT INTO public.accessibility_points (campus_id, type, location, description, status, created_by)
  VALUES (
    v_campus_id, 'ramp',
    extensions.ST_SetSRID(extensions.ST_MakePoint(39.774, 40.996), 4326),
    'User B rampası', 'pending', v_user_b
  )
  RETURNING id INTO v_point_user_b;

  v_blocked := FALSE;
  BEGIN
    UPDATE public.verifications
    SET point_id = v_point_user_b
    WHERE point_id = v_point_pending AND user_id = v_user_b;
  EXCEPTION WHEN check_violation OR insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [4b]: user_b oyunun point_id alanını kendi noktasına değiştirebildi';
  END IF;

  -- 4c. Başkasının noktasına fotoğraf ekleyememeli
  v_blocked := FALSE;
  BEGIN
    INSERT INTO public.point_photos (point_id, storage_path, uploaded_by)
    VALUES (v_point_pending, v_user_b::text || '/yetkisiz.jpg', v_user_b);
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := TRUE;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'FAIL [4c]: user_b başkasının noktasına fotoğraf ekleyebildi';
  END IF;

  -- 4d. Başkasının rejected noktasını ve fotoğrafını görememeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [4d]: user_b başkasının rejected noktasını görebildi';
  END IF;

  SELECT count(*) INTO v_count FROM public.point_photos WHERE point_id = v_point_rejected;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [4d-photo]: user_b başkasının rejected fotoğrafını görebildi';
  END IF;

  -- 4e. Başkasının noktasını güncelleyememeli (0 satır etkilenmeli)
  UPDATE public.accessibility_points
  SET description = 'Yetkisiz değişiklik'
  WHERE id = v_point_pending;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 0 THEN
    RAISE EXCEPTION 'FAIL [4e]: user_b başkasının noktasını güncelleyebildi';
  END IF;

  -- 4f. get_point_detail oy ve fotoğraf sayısını doğru göstermeli; başkasının rejected noktası ve Storage silme kapalı olmalı
  SELECT * INTO v_detail FROM public.get_point_detail(v_point_pending);
  IF v_detail.approve_count <> 1
     OR v_detail.reject_count <> 0
     OR jsonb_array_length(v_detail.photos) <> 2 THEN
    RAISE EXCEPTION 'FAIL [4f-detail]: get_point_detail approve_count=%, photos=% beklenenle uyuşmuyor',
      v_detail.approve_count, jsonb_array_length(v_detail.photos);
  END IF;

  SELECT count(*) INTO v_count FROM public.get_point_detail(v_point_rejected);
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL [4f-detail-rej]: user_b başkasının rejected noktasını get_point_detail ile görebildi';
  END IF;

  DELETE FROM storage.objects
  WHERE bucket_id = 'point-photos' AND name = v_storage_path_a;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 0 THEN
    RAISE EXCEPTION 'FAIL [4f-storage-del]: user_b başkasının Storage dosyasını silebildi';
  END IF;

  -- ==========================================================
  -- 5. MODERATÖR TESTLERİ
  -- ==========================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_mod, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_mod::text, true);

  -- 5a. Reddedilen noktayı görebilmeli
  SELECT count(*) INTO v_count FROM public.accessibility_points WHERE id = v_point_rejected;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL [5a]: moderatör rejected noktayı göremedi';
  END IF;

  -- 5b. Pending noktayı onaylayabilmeli
  UPDATE public.accessibility_points
  SET status = 'approved'
  WHERE id = v_point_pending;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'FAIL [5b]: moderatör noktayı onaylayamadı';
  END IF;

  -- 5c. Moderatör rejected nokta detayını görebilmeli ve Storage dosyasını silebilmeli
  SELECT * INTO v_detail FROM public.get_point_detail(v_point_rejected);
  IF v_detail.id IS DISTINCT FROM v_point_rejected
     OR jsonb_array_length(v_detail.photos) <> 1 THEN
    RAISE EXCEPTION 'FAIL [5c-detail]: moderatör rejected nokta detayını göremedi';
  END IF;

  DELETE FROM storage.objects
  WHERE bucket_id = 'point-photos' AND name = v_storage_path_a;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'FAIL [5c-storage-del]: moderatör point-photos dosyasını silemedi';
  END IF;

  RESET ROLE;
  RAISE NOTICE 'PASS: Tüm RLS, Storage/fotoğraf, kampüs sınırı, bbox ve nokta detayı testleri başarıyla geçti.';
END $$;

ROLLBACK;