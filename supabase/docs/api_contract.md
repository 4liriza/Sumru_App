# Sumru Backend API ve Storage Sözleşmesi (`supabase/`)

Bu belge, mobil istemcinin (`mobile/`) Supabase PostgREST, RPC ve Storage katmanlarıyla kurduğu sözleşmeyi tanımlar.

- **Şema kaynağı:** `supabase/migrations/`
- **Erişim modeli:** Harita ve nokta okuma giriş gerektirmez (`anon`). Nokta ekleme, fotoğraf yükleme ve oy verme giriş gerektirir (`authenticated`).
- **Ortam değişkenleri:** İstemcide yalnızca `EXPO_PUBLIC_SUPABASE_URL` ve publishable/anon anahtar kullanılır. `service_role` / `sb_secret_` anahtarı istemciye asla girmez.

---

## 1. Harita Görünümündeki Noktalar — `points_in_bbox` (RPC)

Harita ekranında görünen dikdörtgen alandaki (`bounding box`) erişilebilirlik noktalarını PostGIS GIST indeksiyle getirir. `SECURITY INVOKER` olarak çalışır; RLS kurallarını uygular (`anon` yalnız `pending` ve `approved` noktaları görür).

### Parametreler

| Parametre | SQL Tipi | Zorunlu | Açıklama |
|---|---|---|---|
| `min_lng` | `DOUBLE PRECISION` | Evet | Sol (batı) boylam (WGS84 / SRID 4326) |
| `min_lat` | `DOUBLE PRECISION` | Evet | Alt (güney) enlem |
| `max_lng` | `DOUBLE PRECISION` | Evet | Sağ (doğu) boylam |
| `max_lat` | `DOUBLE PRECISION` | Evet | Üst (kuzey) enlem |
| `point_types` | `TEXT[]` | Hayır (`NULL`) | Tür filtresi: `'ramp' \| 'elevator' \| 'accessible_wc' \| 'accessible_parking'` |

### Dönüş Şeması (TypeScript)

```ts
export type AccessibilityPointType =
  | 'ramp'
  | 'elevator'
  | 'accessible_wc'
  | 'accessible_parking';

export type AccessibilityPointStatus = 'pending' | 'approved' | 'rejected';

export interface BboxPointRow {
  id: string; // UUID
  campus_id: string; // UUID
  type: AccessibilityPointType;
  lat: number;
  lng: number;
  description: string;
  status: AccessibilityPointStatus;
  slope_pct: number | null;
  width_cm: number | null;
  photo_count: number;
  created_at: string; // ISO 8601 TIMESTAMPTZ
  updated_at: string; // ISO 8601 TIMESTAMPTZ
}
```

### Örnek Çağrı (`supabase-js`)

```ts
const { data, error } = await supabase.rpc('points_in_bbox', {
  min_lng: 39.763,
  min_lat: 40.99,
  max_lng: 39.782,
  max_lat: 41.001,
  point_types: null, // veya ['ramp', 'elevator']
});
```

---

## 2. Tek Nokta Detayı — `get_point_detail` (RPC)

Seçilen erişilebilirlik noktasının tüm bilgilerini, fotoğraflarını (kronolojik sırada JSON dizisi) ve doğrulama oy sayılarını tek sorguda döner. `SECURITY INVOKER` olarak çalışır; erişim izni olmayan (ör. `anon` için `rejected`) kayıtlar boş dizi döner.

### Parametreler

| Parametre | SQL Tipi | Zorunlu | Açıklama |
|---|---|---|---|
| `p_point_id` | `UUID` | Evet | `accessibility_points.id` |

### Dönüş Şeması (TypeScript)

```ts
export interface PointPhotoItem {
  id: string; // UUID
  storage_path: string; // örn: "{user_id}/{point_id}/1701800000.jpg"
  created_at: string; // ISO 8601 TIMESTAMPTZ
}

export interface PointDetailRow {
  id: string; // UUID
  campus_id: string; // UUID
  type: AccessibilityPointType;
  lat: number;
  lng: number;
  description: string;
  status: AccessibilityPointStatus;
  slope_pct: number | null;
  width_cm: number | null;
  created_by: string | null; // Seed verilerinde null olabilir
  created_at: string;
  updated_at: string;
  photos: PointPhotoItem[];
  approve_count: number;
  reject_count: number;
}
```

### Örnek Çağrı (`supabase-js`)

```ts
const { data, error } = await supabase
  .rpc('get_point_detail', { p_point_id: pointId })
  .maybeSingle();
```

---

## 3. Fotoğraf Depolama — `point-photos` (Supabase Storage)

### Bucket Ayarları

| Ayar | Değer |
|---|---|
| Bucket ID | `point-photos` |
| Erişim (`public`) | `true` (herkes okuyabilir) |
| Azami dosya boyutu | `5 MB` (`5242880` bayt) |
| İzinli MIME türleri | `image/jpeg`, `image/png`, `image/webp` |

### Klasör ve Yetki Kuralları (`storage.objects` RLS)

- **Yol kuralı:** `{user_id}/{point_id}/{dosya_adi}.jpg`
  - İlk klasör segmenti (`(storage.foldername(name))[1]`) mutlaka giriş yapan kullanıcının `auth.uid()` değeriyle eşleşmelidir; aksi hâlde `INSERT` reddedilir.
- **Okuma (`SELECT`):** `anon` ve `authenticated` tüm `point-photos` nesnelerini okuyabilir.
- **Yükleme (`INSERT`):** Yalnızca `authenticated` kullanıcı kendi `{user_id}/` klasörüne yükleyebilir.
- **Güncelleme / Silme (`UPDATE`, `DELETE`):** Yalnızca dosya sahibi (`{user_id}/` klasörü) veya `moderator` rolü.
- **İstemci tarafı küçültme önerisi:** Mobil bağlantıda hız ve depolama kotası için fotoğraf yüklemeden önce en uzun kenarı en fazla `1600 px`, JPEG kalitesi `0.8` olacak şekilde küçültülmesi önerilir (sunucu üst sınırı 5 MB'tır).

### Fotoğraf URL'si Üretme

`get_point_detail` içindeki her `photo.storage_path` değeri için:

```ts
const { data } = supabase.storage
  .from('point-photos')
  .getPublicUrl(photo.storage_path);
// data.publicUrl -> Image source uri
```

### Fotoğraf Yükleme Akışı (Girişli Kullanıcı)

1. Önce `public.accessibility_points` tablosuna nokta eklenir (`status: 'pending'`, `created_by: user.id`) ve dönen `point.id` alınır.
2. Fotoğraf `point-photos` bucket'ına `${user.id}/${point.id}/${Date.now()}.jpg` yoluyla yüklenir (`contentType: 'image/jpeg'`).
3. Yükleme başarılıysa `public.point_photos` tablosuna `{ point_id: point.id, storage_path, uploaded_by: user.id }` satırı eklenir.

---

## 4. Doğrudan Okunabilir Referans Tabloları (PostgREST)

Aşağıdaki tablolarda `lat` ve `lng` sütunları `DOUBLE PRECISION GENERATED ALWAYS ... STORED` olarak tanımlıdır; istemcinin PostGIS WKB çözümlemesi yapmasına gerek yoktur:

- `public.campuses` (`id`, `slug`, `name`, `boundary`, `center`)
- `public.buildings` (`id`, `campus_id`, `name`, `code`, `lat`, `lng`)
- `public.building_entrances` (`id`, `building_id`, `label`, `is_main`, `is_accessible`, `description`, `lat`, `lng`)
- `public.pois` (`id`, `campus_id`, `building_id`, `default_entrance_id`, `name`, `category`, `lat`, `lng`)

---

## 5. Önemli Hata Kodları (İstemci Eşlemesi İçin)

| Postgres `code` | Kaynak | İstemci Davranışı (i18n anahtarıyla gösterilir) |
|---|---|---|
| `23514` | `enforce_point_within_campus` tetikleyicisi | Seçilen konum kampüs sınırı dışında; kullanıcıya kampüs içi konum seçmesi bildirilir. |
| `23514` | `accessibility_points` `CHECK` kısıtları | Boş açıklama, geçersiz tür veya aralık dışı eğim/genişlik. |
| `23514` | `prevent_verification_target_change` | Oy kaydında `point_id`/`user_id` değiştirilemez. |
| `42501` | RLS / yetki ihlali | Giriş gerekli veya bu işlem için yetki yok. |
| `23505` | `verifications_unique_user_point` | Kullanıcı bu noktaya daha önce oy vermiş. |
