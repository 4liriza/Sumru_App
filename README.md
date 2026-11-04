# Sumru

Engelli bireyler (yürüme, görme, işitme, zihinsel) için erişilebilir kampüs ve şehir navigasyonu. Mobil uygulama (iOS + Android), Pilot bölge: KTÜ kampüsü. Sistem kuruma bağımsız ve çok bölgeli tasarlanır.

Bu bir bitirme projesidir (TÜBİTAK 2209-A başvurusu ile birlikte yürütülür). Web sürümü yoktur.

## Teknoloji

| Katman | Seçim |
|---|---|
| Mobil | React Native + Expo (TypeScript), Expo Router |
| Harita altlığı | Google Maps (react-native-maps; map ID kullanılmaz) |
| Backend | Supabase (PostgreSQL + PostGIS, Auth, Storage, RLS) |
| Rotalama | Kendi yaya grafımız + pgRouting (rota Google'dan alınmaz) |
| CI | GitHub Actions |
| Test (mobil) | jest-expo + @testing-library/react-native |

## Depo düzeni ve sahipler

Herkes yalnızca kendi klasöründe çalışır. Başkasının klasöründe değişiklik gerekiyorsa önce sahibine sor.

| Yol | Sahip | İçerik |
|---|---|---|
| `mobile/` | Cem | Expo uygulaması, mobil mimari notları (`mobile/architecture.md`) |
| `supabase/` | Ali | Migration dosyaları, veri modeli, RLS |
| Rotalama (pgRouting, OSM içe aktarma) | Burak | Klasör adı Burak ile netleşecek; netleşene kadar buraya yazılmaz |
| `.github/workflows/mobile-*.yml` | Cem | Mobil CI. Diğer iş akışları ilgili kişinin dosya önekiyle ayrılır |
| `CLAUDE.md` | Ortak | Tüm ajanların ve ekibin uyduğu değişmez proje kararları. Değiştirmeden önce ekiple konuş |

Repoya girmeyenler (`.gitignore`'da): `Dokumanlar/` (TÜBİTAK ve proje planı taslakları), `Product_Ownerın_Not_Defteri/` (iç plan notları), `.claude/`, `CLAUDE.local.md`, `.env*`.

## Çalışma kuralları

- **Plan Trello'dadır.** Görev, sprint ve öncelik kararları Trello panosundadır; repoda plan değiştirilmez.
- **Commit mesajı:** `T-<Trello kart no>: kısa açıklama` (örn. `T-22: Expo iskeleti kuruldu`).
- **Küçük, tek amaçlı commit.** Bir commit bir kartın işini taşır.
- **Co-Authored-By, "Generated with Claude" gibi satırlar eklenmez.** Yapay zekâ araçları kullanılsa bile commit yalnızca kendi git kimliğinle atılır; ortak yazar veya bot hesabı eklenmez. Claude Code kullanıyorsan yerel `.claude/settings.json` dosyana şunu koy (bu dosya repoya girmez):
  ```json
  { "attribution": { "commit": "", "pr": "" }, "includeCoAuthoredBy": false }
  ```
- **Gizli anahtar repoya girmez.** Supabase anahtarı, Google Maps API anahtarı vb. `.env` dosyasında durur (`.env` ignore'dadır). Repoda yalnızca `.env.example` bulunur. Mobil pakete gömülen `EXPO_PUBLIC_` değişkenlerine gizli değer koyma. `service_role` anahtarı istemciye asla girmez.
- **Metinler çeviri dosyasındadır.** Kullanıcıya görünen metin koda gömülmez. KTÜ'ye özgü ad, koordinat veya kural koda yazılmaz; bölge verisi veritabanındadır.
- **Erişilebilirlik zorunludur.** Her ekranda ekran okuyucu etiketi, en az 44×44 pt dokunma alanı, en az 4.5:1 kontrast. Hiçbir bilgi yalnızca renkle veya yalnızca sesle verilmez.
- **Test yazmadan iş bitmiş sayılmaz.** Bir değişiklik PR'dan önce lint, tip kontrolü ve testten geçer (CI de çalıştırır).

## Mobil geliştirme (Expo iskeleti kurulunca geçerli olacak)

```bash
cd mobile
npm install
npm run lint
npm run typecheck
npm test
```

Mobil iskelet henüz kurulmadı (Trello T-22). Komutlar kurulunca çalışır.

## Veri ve lisans

Harita verisi OpenStreetMap katkıcılarına aittir (© OpenStreetMap katkıcıları; ekranda atıf gösterilir). Açık kaynak lisans kararı henüz verilmedi.
