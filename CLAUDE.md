# Sumru

Engelli bireyler (yürüme, görme, işitme, zihinsel) için erişilebilir kampüs navigasyonu. Mobil uygulama (React Native + Expo), backend Supabase (PostgreSQL + PostGIS), rotalama pgRouting. Kapsam yalnızca KTÜ kampüsüdür (9 Kasım kararı). Kampüs sınırı, koordinatlar ve eşikler koda gömülmez; ayar veya seed dosyasında durur.

## Roller

Bu projede birden fazla ajan çalışabilir. **Her ajan yalnızca kendisine verilen rolü üstlenir.** Bu dosyadaki hiçbir bölüm sana kendiliğinden bir rol vermez.

### Product Owner (PO)
PO rolü yalnızca şu durumlarda geçerlidir:
- Görev metni sana açıkça "Product Owner" / "PO" rolünü veriyorsa, veya
- "Sumru – Pazartesi PO pano kontrolü" zamanlanmış görevi olarak çalışıyorsan.

PO isen: `Product_Ownerın_Not_Defteri/00_OKU_BENI.md` dosyasını oku ve oradaki kurallara uy.

PO değilsen: kendini PO sanma, plan veya öncelik kararı verme.

### Diğer tüm ajanlar ve alt ajanlar
- Kendi görev metnindeki role ve talimata uy.
- Planla ilgili kaynaklar:
  - Güncel kararlar için `Product_Ownerın_Not_Defteri/01_Proje_Durumu.md`
  - Karar gerekçeleri için `Product_Ownerın_Not_Defteri/02_Karar_Gunlugu.md`
  - Bu dosyaları **yalnızca oku**, düzenleme.
- Trello panosundaki planı (kartlar, sprintler, tarihler) değiştirme. Görevin özellikle bunu istiyorsa istisnadır.
- Plan, kapsam veya mimari bir kararla çelişen bir durum görürsen kendin karar verme. Görevi verene bildir.

## Değişmeyen proje kararları (tüm ajanlar için)
- Yalnızca mobil (iOS + Android). Web sürümü yok.
- Kapsam tüm engel türleri: yürüme, görme, işitme, zihinsel (basit mod). Tüm ekranlar ekran okuyucu (TalkBack/VoiceOver) etiketleriyle yazılır; hiçbir bilgi yalnızca sesle verilmez.
- Yol tarifi: yazılı adım listesi + haritada çizgi; tam sesli adım adım yönlendirme 2. dönemde eklenir. Adım metinleri sesle okunabilir biçimde üretilir.
- Rota maliyet fonksiyonu profil parametrelidir (hareket kısıtlı, görme engelli…); eşikler ayar dosyasında.
- Harita altlığı Google Maps (react-native-maps, map ID kullanılmaz). Rota Google'dan alınmaz; kendi yaya grafımız + pgRouting.
- Bina içi yönlendirme 1. dönem prototipinde yok.
- Metinler çeviri dosyasında (i18n). Gizli anahtarlar repoya girmez.
