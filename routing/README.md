# Sumru Rotalama (`routing/`) — OSM + pgRouting + Supabase RPC

Bu klasör, Sumru'nun KTÜ Kanuni Kampüsü (`slug = 'ktu-kanuni'`) dış mekân yaya grafı ve erişilebilir rotalama altyapısını içerir.

* **Ali'nin Supabase şemasıyla birebir uyum:** PostGIS ve pgRouting `extensions` şemasından kullanılır; tablolar `routing` şemasında (`routing.osm_import_runs`, `routing.raw_edges`, `routing.outdoor_nodes`, `routing.outdoor_edges`, `routing.campus_graph_meta`) durur ve `public.campuses(id)` / `public.building_entrances(id)` / `public.accessibility_points(id)` tablolarına foreign key ile bağlanır.
* **Cem'in mobil uygulamasıyla birebir uyum:** `public.calculate_route` RPC'si `polyline` dizisini doğrudan `mobile/src/components/map/types.ts` içindeki `MapCoordinate` (`{ latitude, longitude }`) formatında ve Türkçe, ekran okuyucu uyumlu yazılı adım listesi (`written_steps`) ile döner.
* **Sabit koordinat ve eşik yok:** Kampüs sınırı [config/ktu_kanuni_polygon.geojson](config/ktu_kanuni_polygon.geojson), TS 9111 eşikleri [config/thresholds_ts9111.json](config/thresholds_ts9111.json), 5 odak bina [config/focus_buildings_ktu_kanuni.json](config/focus_buildings_ktu_kanuni.json) dosyalarındadır.

---

## 1. Yerel Kurulum ve Uçtan Uca Test (Ali'nin Gerçek Şemasıyla)

```bash
cd routing
docker compose up -d
pip install -r requirements.txt

# 1. Kampüs poligonundan OSM yaya ağını çek (data/ gitignored'dır)
python scripts/fetch_osm.py --polygon config/ktu_kanuni_polygon.geojson

# 2. supabase/migrations/ + supabase/seed.sql üstüne OSM yaya grafını aktar
python scripts/import_to_pgrouting.py --local-dev

# 3. RPC doğrulaması (`anon` rolü, desteklenmeyen profil hatası, H1 merdivenli/merdivensiz kıyaslama)
python scripts/route_query.py --campus-slug ktu-kanuni --verify-all

# 4. SQL ve Python test paketleri (CI'da .github/workflows/supabase-ci.yml ile otomatik koşar)
psql -d sumru_local -U postgres -v ON_ERROR_STOP=1 -f ../supabase/tests/rls_policies.test.sql
psql -d sumru_local -U postgres -v ON_ERROR_STOP=1 -f ../supabase/tests/routing_rpc.test.sql
python -m unittest discover -s tests -p "test_*.py" -v

# 5. İsteğe bağlı: tarayıcı önizleme haritası oluştur (poligondan dinamik merkezli)
python scripts/build_preview_map.py --campus-slug ktu-kanuni
```

## 2. Supabase'e Taşıma

Şema, RPC fonksiyonları ve 5 odak bina + 10 giriş verisi artık doğrudan standart Supabase dosyalarındadır:
* Migration'lar: `supabase/migrations/20261207135052_routing_schema_init.sql` ve `supabase/migrations/20261207135144_routing_rpc_calculate_route.sql`
* Kampüs + 5 odak bina + 10 giriş seed verisi: `supabase/seed.sql`

Migration ve seed uygulandıktan sonra yalnızca `routing.*` yaya grafını yüklemek için `.env.example` dosyasını `routing/.env` olarak kopyalayıp Supabase `DATABASE_URL` değerini girin (`.env` git'e girmez):
```bash
python routing/scripts/import_to_pgrouting.py \
  --polygon routing/config/ktu_kanuni_polygon.geojson \
  --thresholds routing/config/thresholds_ts9111.json
```

## 3. Supabase RPC Sözleşmesi (`T-16` / `T-67`)

* **`public.calculate_route(p_campus_slug, p_start_lat, p_start_lng, p_end_lat, p_end_lng, p_profile DEFAULT 'hareket_kisitli')`**
* **`public.calculate_route_between_buildings(p_campus_slug, p_start_building_code, p_end_building_code, p_profile DEFAULT 'hareket_kisitli')`**
* **Yetki:** `SECURITY DEFINER`, `GRANT EXECUTE ... TO anon, authenticated`.
* **Profiller:** `'hareket_kisitli'` (varsayılan, `is_stairs = TRUE` ve geçilemez kenarları dışlar) ve `'standart'` (H1 kıyaslama). Diğer profiller (ör. `'gorme_engelli'`) için açık `SQLSTATE 22023` hatası döner.
* **Hata anahtarları (`error.details`):** `route.error.invalid_profile`, `route.error.invalid_coordinates`, `route.error.campus_not_found`, `route.error.out_of_campus`, `route.error.too_far_from_path`, `route.error.no_route`, `route.error.building_not_found`. Başlangıç ve bitiş aynı noktadaysa hata yerine 0 m varış (`already_at_destination: true`) yanıtı döner.
* **i18n uyumu:** Her adım yapılandırılmış alanlar (`turn`, `highway_key`, `road_name`, `distance_m`, `is_steps`, `instruction_key`, `instruction_params`) içerir; mobil uygulama metni kendi i18n dosyasından kurar, `instruction` alanı Türkçe yedek metindir.
* **H1 Kıyaslama Ölçütü (`KTU-REK` → `KTU-EEMBM`):** `standart` = **723,4 m** (2 merdiven, 17 adım) vs. `hareket_kisitli` = **844,6 m** (0 merdiven, 8 adım).

## 4. Belgeler
* Motor seçimi (Trabzon ölçeği + yeni kampüs kolaylığı): [docs/MOTOR_KARARI.md](docs/MOTOR_KARARI.md)
* 5 odak bina, ana/erişilebilir girişler ve 18 noktalı saha planı: [docs/HEDEF_BINALAR_VE_SAHA_PLANI.md](docs/HEDEF_BINALAR_VE_SAHA_PLANI.md)
