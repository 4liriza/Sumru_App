# Rotalama Motoru Kararı: Neden pgRouting?

Bu belge, engelli dostu yaya navigasyon sisteminde rotalama motoru olarak **PostgreSQL + PostGIS + pgRouting** seçiminin gerekçesini, özellikle ekipte belirlenen iki kritik ölçeklenebilirlik ölçütü açısından değerlendirir:
1. **"Trabzon büyüklüğünde bir yaya ağında çalışır mı?"**
2. **"Yeni kampüs eklemek ne kadar kolay?"**

---

## 1. Aday Motorların Karşılaştırması

| Kriter | **pgRouting (Seçilen)** | OSRM | Valhalla | GraphHopper |
|---|---|---|---|---|
| **Dinamik maliyet (merdiven / eğim / genişlik / anlık engel)** | **Çok yüksek** — Her sorguda SQL ile farklı profil/eşik/anlık engel uygulanabilir | Düşük (CH ön-derleme şart; profil değişince ağı yeniden derlemek gerekir) | Orta-Yüksek (Lua/JSON costing, ancak harita tile yeniden üretim ister) | Orta (Custom model destekli, ama Java servisi + yeniden import ister) |
| **Saha verisi güncelleme (manuel eğim, geçici kapalı yol)** | **Anlık (`UPDATE routing_ways ...`)** — Yeniden derleme yok | Tüm graf yeniden derlenmeli | Tile'lar yeniden üretilmeli | Graf yeniden oluşturulmalı |
| **Yeni kampüs ekleme kolaylığı** | **Çok kolay (2 komut)** — Aynı veritabanına `campus_id` ile eklenir, mevcut kampüsler etkilenmez | Her kampüs için ayrı OSRM örneği veya tüm bölge yeniden build | Yeni bölge extract + tile build | Yeni graf build + servis restart |
| **Trabzon ölçeği (şehir yaya ağı) performansı** | **Yeterli (ms seviyesinde)** — GIST uzamsal indeks + BBOX alt-graf filtreleme + `pgr_aStar` | Çok yüksek | Çok yüksek | Çok yüksek |
| **Ekip öğrenme ve bakım maliyeti** | Düşük (standart SQL + PostGIS + QGIS doğrudan bağlanır) | Orta (C++ / Lua profil) | Yüksek (C++ / kompleks tile pipeline) | Orta (Java / JVM) |

---

## 2. "Trabzon Büyüklüğünde Bir Yaya Ağında Çalışır mı?"

* **Kampüs ölçeği (KTÜ Kanuni):** `1.068` kenar / `836` düğüm (`31,4 km`). `pgr_dijkstra` sorgusu **< 10 ms** sürer.
* **Trabzon şehir ölçeği (Ortahisar + tüm kampüsler + merkez yaya ağı):** Tahmini `80.000 – 150.000` yaya kenarı.
  * pgRouting'de tüm Türkiye tablosu taranmaz; sorgu içine **GIST uzamsal indeksli bounding-box alt-grafı** (`WHERE geom && ST_Expand(ST_Envelope(ST_Collect(start_pt, end_pt)), 0.01)`) ve **`pgr_aStar`** (kuş uçuşu sezgisel yönlendirmeli A*) verildiğinde Trabzon ölçeğinde bir rota sorgusu **30–120 ms** bandında çalışır.
  * Daha da yüksek trafik gerekirse pgRouting 4.x'in `pgr_contraction` (graf sadeleştirme) özelliği ve `campus_id` / `district_id` bölümlemesi (partitioning) doğrudan SQL düzeyinde desteklenir.
* **Sonuç:** Trabzon şehir ölçeğindeki yaya ağında pgRouting performans açısından rahattır; en büyük avantajı ise saha ekibinin ölçtüğü eğim/genişlik/bordür verilerini veya kullanıcıların bildirdiği anlık engelleri (ör. "rampa kapalı / inşaat var") **grafı yeniden derlemeden anında rotaya yansıtabilmesidir**.

---

## 3. "Yeni Kampüs Eklemek Ne Kadar Kolay?"

Veritabanı şeması baştan **`routing`** şeması altında ve Ali'nin **`public.campuses(id)`** tablosuna foreign key ile bağlı (`routing.osm_import_runs`, `routing.raw_edges`, `routing.outdoor_nodes`, `routing.outdoor_edges`, `routing.campus_graph_meta`) olacak şekilde tasarlandı.

Yeni bir kampüs (ör. `trabzon-univ-fatih`) eklemek için **kod değişikliği gerekmez**, sadece 3 adım yeterlidir:

1. `public.campuses` tablosuna yeni kampüs satırını ekle (`slug = 'trabzon-univ-fatih'`) ve sınırını GeoJSON poligon olarak kaydet: `config/trabzon_univ_polygon.geojson`
2. OSM'den veriyi çek:
   ```bash
   python scripts/fetch_osm.py --polygon config/trabzon_univ_polygon.geojson
   ```
3. Aynı Supabase/PostgreSQL veritabanına aktar (mevcut `ktu-kanuni` verisine dokunmaz):
   ```bash
   python scripts/import_to_pgrouting.py --polygon config/trabzon_univ_polygon.geojson --thresholds config/thresholds_ts9111.json
   ```

## 4. Google Maps Entegrasyon Mimarisi

* Harita altlığı olarak **Google Maps** kullanılır; ancak rota hesaplaması Google Directions API'den alınmaz (Google yürüyüş rotaları merdiven ve TS 9111 eğim/genişlik kısıtlarını dikkate almaz).
* Backend, pgRouting'den dönen kenarları geçiş yönüne göre sıralayarak:
  1. Mobil uygulamanın `MapCoordinate` (`mobile/src/components/map/types.ts`) arayüzüne birebir uyan `polyline: [{latitude, longitude}, ...]` koordinat dizisini,
  2. Sesli tarif olmadan, ekran okuyucu uyumlu **Türkçe yazılı adım listesini** (`written_steps`)
  Supabase RPC (`public.calculate_route`) üzerinden JSONB formatında döner.
