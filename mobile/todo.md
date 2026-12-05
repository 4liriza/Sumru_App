# Görevler (Cem)

Kaynak: Trello "Sumru" panosu, [Cem] kartları (29 Kasım 2026 okundu; Sprint 3, 28 Kasım yeniden planı). Sıra ve tarih Trello'dandır; Tech Lead değiştirmez. Görev kimliği = Trello kart numarası.
Başlangıç commit: 431fa21a466f65ffe43b0c948f93185dd70b3c54

## Bekleyen (kodlanacak)
- [ ] T-51 Harita nokta katmanı, başlangıç, örnek veriyle (4 sa, son 6 Aralık). T-22 sarmalayıcısına bağlı. Kabul kriterine eklenmesi önerilen (Trello değişikliği PO/Cem kararı): TD-7 (yakınlaştırma düğmeleri, metinli liste) ve TD-8 (nokta türü şekil/ikon/etiket).

## Kod dışı (Cem'in kendi işi, Tech Lead yönetmez)
- [ ] T-21 Figma: prototip ekranları (3 sa, son 3 Aralık).

## Devam eden
- T-22 Expo iskeleti + spike + harita sarmalayıcı + i18n + CI (12 sa, son 2 Aralık): kod tarafı yerelde tamam, push ve cihaz doğrulaması bekliyor.
  - [x] T-22a Expo + TypeScript + Expo Router iskeleti, ESLint + Prettier, jest-expo (ee29ddb, d856463)
  - [x] T-22b i18next (d6b8ba8)
  - [x] T-22c Harita sarmalayıcı, KTÜ bölgesi ayar dosyasında, örnek polyline, ön plan konum, OSM atfı (b09f647, 4afbadd, 12b2dea, 74e9f48). Cihazda DOĞRULANMADI.
  - [x] T-22d GitHub Actions mobil CI (572007b). Push edilmediği için henüz çalışmadı.
  - [ ] Cem: Google Cloud projesi + iki kısıtlı anahtar (Android: paket adı + SHA-1; iOS: bundle ID; yalnızca Maps SDK), `mobile/.env`'e yaz
  - [ ] Cem: development build ile telefonda/simülatörde KTÜ haritasını aç, TD-11 maddelerini VoiceOver/TalkBack ile dene
  - [ ] Cem: push onayı

## Tamamlanan
Önceki Kasım kartları (T-19, T-50, T-91, T-20) Trello'da To-Do Cem'de görünmüyor; durumları teyit edilmedi. T-20 spike kartı T-22'ye katıldı.
