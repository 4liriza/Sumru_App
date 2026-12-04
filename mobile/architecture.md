# Mobil mimari (Cem'in alanı)

Kapsam: yalnızca `mobile/`. Supabase şeması/RLS (Ali) ve rotalama/pgRouting (Burak) bu belgede yalnızca arayüz sözleşmesi olarak yer alır; içeriklerine karar verilmez. Kaynaklar: CLAUDE.md, Trello [Cem] kartları. Bilinmeyen kısım için tahmin yazılmaz, "KARAR BEKLİYOR" yazılır.

## 1. Genel bakış
Sumru: engelli bireyler (yürüme, görme, işitme, zihinsel) için erişilebilir kampüs navigasyonu. Kapsam yalnızca KTÜ kampüsü (9 Kasım kararı). Kampüs sınırı, koordinatlar ve eşikler koda gömülmez; ayar veya seed dosyasında durur.
1. dönem prototip akışları (2 Ocak 2027): girişsiz harita ve 4 tür nokta, nokta detayı, e-posta girişi, fotoğraflı nokta ekleme, hareket kısıtlı profil için dış rota + yazılı adım listesi, engel türü seçimi, i18n.

## 2. Sistem şeması
Mobil uygulama (Expo/React Native) -> Supabase (Auth, PostgREST/RPC, Storage; PostGIS + pgRouting) ; harita altlığı Google Maps (yalnızca altlık). Rota Google'dan alınmaz.

## 3. Teknoloji seçimleri
| Katman | Seçim | Neden |
|---|---|---|
| Mobil | Expo + React Native + TypeScript, Expo Router | Trello T-22; çapraz platform |
| Harita | react-native-maps + Google Maps, map ID yok, kendi sarmalayıcımız | CLAUDE.md; ileride MapLibre'ye geçiş kolay olsun |
| Konum | expo-location (yalnızca ön plan) | T-20 |
| Sesli okuma | expo-speech (2. dönem) | Proje durumu |
| i18n | i18next | T-22 |
| Lint/format | ESLint + Prettier (+ isteğe bağlı Husky) | T-22 |
| CI/CD | GitHub Actions (lint + typecheck + test her PR'da), EAS Build development profili | T-22; Cem kararı |
| Backend | Supabase (Ali) | CLAUDE.md |

## 4. Klasör yapısı ve katmanlar
Mevcut düzen (T-22 sonrası, katmanlar gerektikçe eklenir; Cem'in onayı bekleniyor, katmanları şimdi tanımlama seçeneği açık):
- `src/app/` Expo Router rotaları (`_layout.tsx`, `index.tsx`)
- `src/components/map/` tek harita sarmalayıcı (`SumruMap`, kendi tipleri); `react-native-maps`'e yalnızca burası dokunur (ESLint `no-restricted-imports`)
- `src/config/` ayar dosyaları (`default-region.ts` KTÜ başlangıç bölgesi, ileride bölge verisinden; `maps.ts`)
- `src/location/` ön plan konum izni hook'u
- `src/i18n/` i18next başlatma + `locales/tr.json`
- `src/spike/` örnek/sahte veri, T-51'de silinecek
- `src/__tests__/`, `src/test/setup.ts` testler ve kurulum
Sabit kural: harita çağrıları yalnızca harita sarmalayıcı bileşeninden geçer.

## 5. Veri modeli
Ali'nin ER diyagramı ve Supabase şeması (T-49) esastır; mobil taraf yalnızca sözleşmeyi tüketir. KARAR BEKLİYOR: sözleşme hazır olana kadar nokta katmanı örnek (sahte) veriyle çalışır (T-51).

## 6. API sözleşmesi
KARAR BEKLİYOR: Ali (veri/auth) ve Burak (rota API, adım metinleri) sözleşmeleri yazılınca buraya işlenir. Sözleşmede olmayan uç nokta kullanılmaz.

## 7. Kimlik doğrulama ve yetkilendirme
E-posta + şifre (Supabase Auth); harita girişsiz açılır. Oturum belirteci expo-secure-store'da. KARAR BEKLİYOR: supabase-js için depolama bağdaştırıcısı ayrıntısı (SecureStore boyut sınırı) T-22'de netleşecek.

## 8. Güvenlik ilkeleri
- Girdi doğrulama sunucuda (RLS/DB) yapılır; istemci doğrulaması yalnızca kullanım kolaylığıdır.
- Hassas veri güvenli depolamada; log'a belirteç, e-posta, konum yazılmaz.
- Gizli anahtar repoya girmez; `EXPO_PUBLIC_` değişkenleri pakete gömülür, gizli değer taşımaz; service_role anahtarı istemcide yok.
- Google Maps API anahtarı paket adına/imzaya kısıtlı.
- Yeni bağımlılık eklenmeden önce gerekçe yazılır.
- Konum izni yalnızca ön planda; izin reddedilse de harita çalışır.

## 9. Kodlama standartları
- TypeScript strict; ESLint + Prettier temiz.
- Tüm kullanıcı metinleri i18n dosyasında; KTÜ'ye özgü değer yok.
- Erişilebilirlik: etiket/rol/ipucu, 44×44 pt, 4.5:1 kontrast, dinamik yazı; hiçbir bilgi yalnızca renk veya sesle verilmez.
- Kritik mantık testli. Bitti tanımı: PO'nun 2 Kasım User Story kartındaki liste.
- Commit: `T-<Trello kart no>: kısa açıklama`.

## 10. Kararlar günlüğü (ADR)
| Tarih | Karar | Gerekçe | Alternatifler | Karar veren |
|---|---|---|---|---|
| 2026-11-04 | Mobil Tech Lead dosyaları `mobile/` altında; kişisel kurallar `CLAUDE.local.md`'de | Ali ve Burak'ın dosyalarına bulaşmamak | Paylaşılan CLAUDE.md'yi düzenlemek | Cem |
| 2026-11-04 | CI/CD: GitHub Actions | T-22 ile uyumlu | Yok | Cem |
| 2026-11-04 | Görev kimliği = Trello kart numarası (T-22 vb.) | Trello ile bire bir izlenebilirlik | T-001 sıralı numara | Cem (öneriyi kabul etti) |
| 2026-11-04 | Test çatısı: jest-expo + @testing-library/react-native; paket yöneticisi: npm | Expo varsayılanı, RN bileşen testine uygun | pnpm; çatısız bırakmak | Cem |
| 2026-11-29 | T-22: Expo SDK 58, `app.config.ts`, uygulama kimliği `com.sumru.app` (varsayım; Cem itiraz etmedi), harita anahtarları react-native-maps eklentisine ortam değişkeninden verilir, `react-dom` override 19.3.0 | Expo/SDK uyumu; Google altlığı için anahtar bağlama | Eski `ios.config`/`android.config` (anahtarı bağlamıyordu) | Tech Lead, ajan bulgusuyla |
| 2026-11-29 | Harita sağlayıcısı yalnızca anahtar varken Google'a zorlanır; anahtarsız iOS Apple Maps'e düşebilir (yalnızca geliştirme) | Anahtarsız zorlamak native hata verir | Her zaman Google | Tech Lead, reviewer bulgusuyla |
| 2026-11-04 | GitHub kapsamı: kod + CLAUDE.md + mobile/ + .github/; Dokumanlar/ ve PO not defteri ignore | Kişisel/iç belgeler repoya girmez | Belgeler de girsin | Cem |

## 11. Açık sorular
Kapandı (2026-11-04, Cem): test çatısı jest-expo + @testing-library/react-native; paket yöneticisi npm; GitHub'a kod, mobile/, .github/ ve CLAUDE.md girer, Dokumanlar/ ve PO not defteri girmez; T-20 ve T-22 henüz yapılmadı.
- KARAR BEKLİYOR: Burak'ın klasör adı (README'de "netleşecek" yazıyor).
- KARAR BEKLİYOR: repo herkese açık (PUBLIC); açık kalacak mı, özel mi olacak?
