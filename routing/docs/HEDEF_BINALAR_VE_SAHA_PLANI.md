# KTÜ Kanuni Kampüsü (`ktu-kanuni`) — 5 Odak Bina, Girişler ve Saha Ölçüm Planı

Bu belge **T-16** kartı kapsamında seçilen **5 odak binayı**, her binanın **ana giriş + erişilebilir giriş** durumunu ve **18 noktalık 2 günlük saha ölçüm planını** özetler.

---

## 1. Seçilen 5 Odak Bina ve Giriş Durumları

| Kod | Odak Bina | Kategori | Merkez Koordinat (OSM) | Ana Giriş | Erişilebilir Giriş |
|---|---|---|---|---|---|
| **FB-01** | **KTÜ Rektörlük** | İdari Bina | `40.997802, 39.770718` | Ön cephe ana girişi *(merdivenli — sahada GPS + basamak ölçülecek)* | Rampa / yan giriş aksı *(sahada GPS, eğim `%` ve kapı genişliği ölçülecek)* |
| **FB-02** | **Elektrik-Elektronik ve Bilgisayar Mühendisliği (EEM/BM)** | Fakülte / Akademik | `40.992723, 39.775077` | OSM `node/6847330114` (`40.993042, 39.775542`, `entrance=main`, `level=0`, `wheelchair=yes`) | Zemin kat `node/6847330114` *(sahada rampa eğimi & kapı genişliği doğrulanacak; ikincil girişler `node/13992616467` ve `node/14064540365` OSM'de `wheelchair=no`)* |
| **FB-03** | **Faik Ahmet Barutçu Kütüphanesi** | Kütüphane | `40.998124, 39.771971` | Ön merdivenli ana giriş *(pgRouting'de ham düğüm merdivene bağlanıyor — sahada GPS doğrulaması)* | Merdivensiz yan/rampa girişi *(pgRouting'de ayrı erişilebilir düğümüne bağlanıyor — sahada GPS + eğim)* |
| **FB-04** | **KTÜ Farabi Hastanesi** | Sağlık / Hastane | `40.992394, 39.769409` | Poliklinik ana girişi *(sahada işaretlenecek)* + OSM `node/11375344750` (`40.993284, 39.768323`, `Acil Giriş`) | Poliklinik düz ayak/rampa engelli girişi + acil önü kaldırım rampası *(sahada ölçülecek)* |
| **FB-05** | **Öğrenci İşleri Daire Başkanlığı** | İdari Bina | `40.998350, 39.767997` | A Kapısı / 15 Temmuz Meydanı aksı ana girişi *(sahada GPS + eşik yüksekliği)* | Engelli rampa girişi + A Kapısı–Öğrenci İşleri kaldırım rampaları *(sahada ölçülecek)* |

---

## 2. Saha Ölçüm Planı (9–11 Aralık 2026 — 2 Gün, 18 Kritik Nokta)

**Takvim Özeti (Sprint 4 — 13 Aralık saha verisi tesliminden önce):**
- **1. Gün:** **9 Aralık 2026 Çarşamba (10:00–13:00)** — Kuzey & Merkez Aksı (9 nokta)
- **2. Gün:** **11 Aralık 2026 Cuma (10:00–13:00)** — Güney & Mühendislik / Hastane Aksı (9 nokta)
- **Yedek Gün (Aralık yağış/hava koşulu):** **12 Aralık 2026 Cumartesi (10:00–13:00)** — Yağış nedeniyle yarım kalan ölçümlerin tamamlanması ve 13 Aralık öncesi CSV/seed doğrulaması.

**Her noktada toplanacak TS 9111 verileri:** GPS koordinatı, fotoğraf, net geçiş genişliği (`cm`), eğim (`%` — telefon eğimölçer / su terazisi), bordür veya basamak yüksekliği (`cm`), rampa varlığı (`var/yok`), yüzey tipi (`asfalt/beton/parke/bozuk`).

### 1. Gün — 9 Aralık 2026 Çarşamba (10:00–13:00) — Kuzey & Merkez Aksı (Öğrenci İşleri ↔ Rektörlük ↔ Kütüphane) — 9 Nokta
1. **N01:** KTÜ A Kapısı yaya girişi (bordür & kaldırım rampası)
2. **N02:** A Kapısı – Öğrenci İşleri yaya yolu eğim ve genişlik ölçümü
3. **N03:** Öğrenci İşleri Daire Başkanlığı **ana girişi** (GPS, eşik/basamak)
4. **N04:** Öğrenci İşleri Daire Başkanlığı **erişilebilir girişi** (rampa eğimi & genişliği)
5. **N05:** 15 Temmuz Demokrasi Alanı – Rektörlük bağlantı kaldırımı (eğim & yüzey)
6. **N06:** KTÜ Rektörlük **ana girişi** (merdiven başı GPS & basamak sayısı)
7. **N07:** KTÜ Rektörlük **erişilebilir girişi** (rampa eğimi, sahanlık, kapı genişliği)
8. **N08:** Faik Ahmet Barutçu Kütüphanesi **ana girişi** (ön merdivenler)
9. **N09:** Faik Ahmet Barutçu Kütüphanesi **erişilebilir girişi** ve Kütüphane–Rektörlük arası bağlantı

### 2. Gün — 11 Aralık 2026 Cuma (10:00–13:00) — Güney & Mühendislik / Hastane Aksı (Rektörlük ↔ EEM/BM ↔ Farabi Hastanesi) — 9 Nokta
10. **N10:** Rektörlük – Milli Egemenlik Caddesi yaya geçidi & kaldırım rampası (H1 ana rota başlangıcı)
11. **N11:** Milli Egemenlik Caddesi orta kesim eğim ve kaldırım genişliği (Rektörlük → Mühendislik yokuşu)
12. **N12:** Mühendislik Dekanlık – EEM/BM arası merdivenli kestirme vs. rampalı alternatif ayrımı
13. **N13:** EEM/BM **ana/erişilebilir girişi** (`node/6847330114` saha doğrulaması: rampa eğimi, kapı genişliği)
14. **N14:** EEM/BM ikincil girişleri (`node/13992616467`, `node/14064540365` — `wheelchair=no` doğrulaması)
15. **N15:** EEM/BM – C Kapısı / Mühendislik aksı kritik bordür ve yüzey geçişi
16. **N16:** Kütüphane / Camii – Farabi Hastanesi bağlantı yokuşu (eğim `%` kritik nokta)
17. **N17:** KTÜ Farabi Hastanesi **poliklinik ana girişi & erişilebilir rampa girişi**
18. **N18:** KTÜ Farabi Hastanesi **Acil Giriş** (`node/11375344750`) önü kaldırım ve yaya geçişi

---

## 3. Supabase RPC Sözleşmesi Taslağı (T-67 ile Uyumlu)

**Fonksiyon:** `public.calculate_route` *(ve bina ID'si için `public.calculate_route_between_buildings`)*

* **Yetki:** `SECURITY DEFINER`, `GRANT EXECUTE TO anon, authenticated`
* **Girdi:**
  ```json
  {
    "p_campus_slug": "ktu-kanuni",
    "p_start_lat": 40.9978019,
    "p_start_lng": 39.7707182,
    "p_end_lat": 40.992723,
    "p_end_lng": 39.7750767,
    "p_profile": "hareket_kisitli"
  }
  ```
* **Profil Değerleri (`T-103` Mobil Engel Türü Seçimi ile Ortak Sözleşme):**
  | Profil Kodu (`p_profile`) | Durum | Açıklama |
  |---|---|---|
  | `hareket_kisitli` | **Aktif (Dönem 1 — Varsayılan)** | Merdiven ve TS 9111 geçilemez kenarları dışlar. |
  | `standart` | **Aktif (Dönem 1 — H1 Kıyaslama)** | Ham en kısa yaya rotası (merdivenli kıyaslama dahil). |
  | `gorme_engelli` | Yakında (Dönem 2) | Şu an çağrılırsa açık `SQLSTATE 22023` hatası döner. |
  | `isitme_engelli` | Yakında (Dönem 2) | Şu an çağrılırsa açık `SQLSTATE 22023` hatası döner. |
  | `basit_mod` | Yakında (Dönem 2) | Şu an çağrılırsa açık `SQLSTATE 22023` hatası döner. |
* **Makine Okunur Hata Anahtarları (`PG_EXCEPTION_DETAIL` / PostgREST `error.details` — `T-67` Sözleşmesi):**
  | `DETAIL` Anahtarı | `ERRCODE` | Ne Zaman Döner? |
  |---|---|---|
  | `route.error.invalid_profile` | `22023` | Desteklenmeyen profil (ör. `gorme_engelli`, `isitme_engelli`, `basit_mod`, `NULL`) |
  | `route.error.invalid_coordinates` | `22023` | `NULL`, `NaN` veya aralık dışı enlem/boylam |
  | `route.error.campus_not_found` | `22023` | Bilinmeyen `p_campus_slug` veya grafı yüklenmemiş kampüs |
  | `route.error.out_of_campus` | `22023` | Başlangıç veya hedef `public.campuses.boundary` dışında |
  | `route.error.too_far_from_path` | `22023` | En yakın yaya yoluna uzaklık `max_snap_distance_m` eşiğinin üstünde |
  | `route.error.no_route` | `P0002` | İki nokta arasında seçilen profil için bağlı rota bulunamadı |
  | `route.error.building_not_found` | `P0002` | `calculate_route_between_buildings` çağrısında bilinmeyen bina kodu |
* **Doğrulamalar & Uç Durumlar:**
  - Başlangıç ve hedef aynı kenarda `same_location_tolerance_m` içindeyse hata yerine `already_at_destination: true`, `total_distance_m: 0` varış yanıtı döner.
  - Farklı `highway` türündeki (ör. `footway` → `residential`) segmentler düz devam edilse bile ayrı adım olarak raporlanır (yalnızca `< 15 m` merdivensiz kısa geçişler birleştirilir).
* **Çıktı (`JSONB`) & i18n Uyumu:** `campus_slug`, `profile`, `voice_guidance: false`, `already_at_destination`, `summary`, `written_steps` (`step_no`, `turn`, `instruction_key`, `instruction_params`, `distance_m`, `highway`, `highway_key`, `road_name`, `is_steps`, `location: {latitude, longitude}` + yedek Türkçe `instruction`), `polyline` (`[{latitude, longitude}, ...]` — Cem'in `MapCoordinate` tipiyle birebir uyumlu), `geojson`. Mobil istemci adım metinlerini `instruction_key` / `turn` / `distance_m` / `road_name` alanlarından kendi `i18n` dosyasıyla üretir; `instruction` yedek metin olarak kalır.
* **Güncel H1 Ölçütü (`KTU-REK` → `KTU-EEMBM`):** `standart` **723,4 m** (2 merdiven, 17 adım) vs. `hareket_kisitli` **844,6 m** (0 merdiven, 8 adım). *(Önceki 904,8 / 967,3 m sayıları farklı nokta çiftinden geliyordu; güncel ortak ölçüt bina→bina 723,4 / 844,6 m'dir.)*
