-- Tekrar çalıştırılabilir (idempotent) başlangıç kampüs verisi
-- KTÜ Kanuni Kampüsü 13 noktalı kesin poligonu (routing/config/ktu_kanuni_polygon.geojson ile birebir eşzamanlı).

INSERT INTO public.campuses (slug, name, boundary, center)
VALUES (
  'ktu-kanuni',
  'KTÜ Kanuni Kampüsü',
  extensions.ST_GeomFromText(
    'POLYGON((39.7640 40.9995, 39.7640 40.9972, 39.7652 40.9958, 39.7666 40.9942, 39.7682 40.9918, 39.7712 40.9912, 39.7770 40.9913, 39.7779 40.9927, 39.7775 40.9958, 39.7756 40.9976, 39.7732 40.9992, 39.7688 40.9997, 39.7640 40.9995))',
    4326
  ),
  extensions.ST_SetSRID(extensions.ST_MakePoint(39.770767, 40.995500), 4326)
)
ON CONFLICT (slug) DO UPDATE
SET
  name = EXCLUDED.name,
  boundary = EXCLUDED.boundary,
  center = EXCLUDED.center,
  updated_at = NOW();

-- 2. KTÜ Kanuni Kampüsü 5 odak bina ve 10 ana/erişilebilir giriş (T-16, idempotent)
-- Not: Var olan giriş UUID'lerini korur (outdoor_nodes.entrance_id ve pois.default_entrance_id kırılmaz).
DO $$
DECLARE
  v_campus_id UUID;
  v_building_id UUID;
  v_rec RECORD;
  v_ent RECORD;
BEGIN
  SELECT id INTO v_campus_id
  FROM public.campuses
  WHERE slug = 'ktu-kanuni';

  IF v_campus_id IS NULL THEN
    RAISE EXCEPTION 'Kampüs bulunamadı: ktu-kanuni';
  END IF;

  FOR v_rec IN
    SELECT * FROM (VALUES
      ('KTU-REK',   'Karadeniz Teknik Üniversitesi Rektörlük',          39.7707182, 40.9978019),
      ('KTU-EEMBM', 'Elektrik-Elektronik ve Bilgisayar Mühendisliği',   39.7750767, 40.9927230),
      ('KTU-KUT',   'Faik Ahmet Barutçu Kütüphanesi',                   39.7719712, 40.9981240),
      ('KTU-FRB',   'KTÜ Farabi Hastanesi',                             39.7694093, 40.9923936),
      ('KTU-OGR',   'Öğrenci İşleri Daire Başkanlığı',                  39.7679967, 40.9983504)
    ) AS b(code, name, lng, lat)
  LOOP
    INSERT INTO public.buildings (campus_id, name, code, centroid)
    VALUES (
      v_campus_id,
      v_rec.name,
      v_rec.code,
      extensions.ST_SetSRID(extensions.ST_MakePoint(v_rec.lng, v_rec.lat), 4326)
    )
    ON CONFLICT (code) DO UPDATE
    SET
      campus_id = EXCLUDED.campus_id,
      name = EXCLUDED.name,
      centroid = EXCLUDED.centroid,
      updated_at = NOW();
  END LOOP;

  FOR v_ent IN
    SELECT * FROM (VALUES
      ('KTU-REK',   'Rektörlük Ana Giriş (Ön Merdiven)',                    39.7707182, 40.9978019, TRUE,  FALSE, 'Ön cephe ana girişi; saha ölçüm gününde GPS ve basamak sayısı kesinleştirilecek.'),
      ('KTU-REK',   'Rektörlük Erişilebilir Giriş (Rampa Aksı)',            39.7706800, 40.9977600, FALSE, TRUE,  'Rampa/yan giriş aksı; sahada GPS, rampa eğimi (%) ve kapı genişliği (cm) doğrulanacak.'),
      ('KTU-EEMBM', 'EEM/BM Ana ve Erişilebilir Giriş (Zemin Kat)',         39.7755420, 40.9930420, TRUE,  TRUE,  'OSM node/6847330114 (entrance=main, level=0, wheelchair=yes); sahada rampa eğimi ve genişlik doğrulanacak.'),
      ('KTU-EEMBM', 'EEM/BM İkincil Giriş (3. Kat)',                        39.7748010, 40.9925190, FALSE, FALSE, 'OSM node/13992616467 (entrance=secondary, level=3, wheelchair=no).'),
      ('KTU-KUT',   'Kütüphane Ana Giriş (Ön Merdivenler)',                 39.7719712, 40.9981240, TRUE,  FALSE, 'Ön merdivenli ana giriş; graf analizinde ham düğüm merdiven segmentine bağlanıyor.'),
      ('KTU-KUT',   'Kütüphane Erişilebilir Giriş (Merdivensiz Aks)',       39.7719100, 40.9980500, FALSE, TRUE,  'Merdivensiz yan/rampa giriş aksı; sahada kesin GPS, rampa eğimi ve zemin durumu ölçülecek.'),
      ('KTU-FRB',   'Farabi Hastanesi Acil Giriş',                          39.7683230, 40.9932840, TRUE,  TRUE,  'OSM node/11375344750 (Acil Giriş); sahada kaldırım rampası ve geçiş genişliği doğrulanacak.'),
      ('KTU-FRB',   'Farabi Hastanesi Poliklinik Erişilebilir Giriş',       39.7694093, 40.9923936, FALSE, TRUE,  'Poliklinik önü düz ayak/rampa girişi; sahada kesin GPS ve eğim ölçülecek.'),
      ('KTU-OGR',   'Öğrenci İşleri Ana Giriş',                             39.7679967, 40.9983504, TRUE,  FALSE, 'A Kapısı - 15 Temmuz Meydanı aksındaki ana giriş; sahada GPS ve eşik yüksekliği ölçülecek.'),
      ('KTU-OGR',   'Öğrenci İşleri Erişilebilir Giriş (Rampa)',            39.7679400, 40.9983200, FALSE, TRUE,  'Engelli rampalı giriş; sahada kesin GPS, rampa eğimi ve kapı genişliği ölçülecek.')
    ) AS e(building_code, label, lng, lat, is_main, is_accessible, description)
  LOOP
    SELECT id INTO v_building_id
    FROM public.buildings
    WHERE code = v_ent.building_code;

    UPDATE public.building_entrances
    SET
      location = extensions.ST_SetSRID(extensions.ST_MakePoint(v_ent.lng, v_ent.lat), 4326),
      is_main = v_ent.is_main,
      is_accessible = v_ent.is_accessible,
      description = v_ent.description,
      updated_at = NOW()
    WHERE building_id = v_building_id
      AND label = v_ent.label;

    IF NOT FOUND THEN
      INSERT INTO public.building_entrances (
        building_id, label, location, is_main, is_accessible, description
      ) VALUES (
        v_building_id,
        v_ent.label,
        extensions.ST_SetSRID(extensions.ST_MakePoint(v_ent.lng, v_ent.lat), 4326),
        v_ent.is_main,
        v_ent.is_accessible,
        v_ent.description
      );
    END IF;
  END LOOP;
END $$;
