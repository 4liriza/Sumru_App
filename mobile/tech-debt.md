# Teknik borç ve riskler

| ID | Konu | Etki | Önem (Y/O/D) | Kaynak (görev/commit) | Durum |
|---|---|---|---|---|---|
| TD-1 | Kasım'da teknik iş yapılmadı; T-22 (iskelet + spike) 2 Aralık'a kaydı | Sprint 3 kontrol noktası (6 Aralık) ve 20 Aralık prototip dondurma riski | Y | Trello 28 Kasım yeniden planı | Açık (T-22 sürüyor) |
| TD-2 | Test çatısı ve paket yöneticisi kararı | Test yazmadan görev bitmiyor; CI kurulamaz | O | mobile/architecture.md bölüm 11 | Kapandı (jest-expo + RTL, npm; Cem, 4 Kasım) |
| TD-3 | npm audit: 22 moderate (glob GHSA-3g3m-2fjr-6pw4), hepsi jest zincirinde | Yalnızca test aracı; uygulama paketine girmiyor | D | T-22a incelemesi (ee29ddb) | Açık; `npm audit fix --force` jest'i bozar, yapma |
| TD-4 | splash-icon.png kullanılmıyor, simgeler create-expo-app yer tutucusu | Marka görseli ve splash yok | D | T-22a incelemesi | Açık |
| TD-6 | i18n: `t()` anahtarları tip denetimli değil (CustomTypeOptions yok); ikinci dil eklenirken `getLocales()` listesindeki ilk desteklenen dile bakılmalı, sahte ikinci dilli test eklenmeli, `jest.doMock` temizliği yapılmalı; expo-localization plugin'i seçeneksiz (etkisiz) | Yazım hatası ekranda anahtar metni olarak görünür; ikinci dil eklenince eksik kalır | D | T-22b incelemesi (d6b8ba8) | Açık; T-22b sonrası, ikinci dil kararında ele al |
| TD-7 | Harita erişilebilirlik alternatifleri yok: yakınlaştırma/konuma git düğmeleri (hareketsiz alternatif, WCAG 2.5.1), nokta/rota için metinli liste görünümü | Ekran okuyucu kullanıcısı rota ve noktaya haritadan ulaşamaz; T-51 öncesi kritik olur | Y | T-22c erişilebilirlik denetimi (b09f647) | Açık; T-51 ve rota ekranı kabul kriterine eklenmeli (Trello değişikliği PO/Cem kararı) |
| TD-8 | Nokta türü için şekil/ikon/etiket alanı yok (MapMarkerData.kind), işaretçiler hep aynı varsayılan iğne | 4 tür şekil + renk + ikonla ayrılamaz | Y | T-22c erişilebilirlik denetimi | Açık; T-51 kapsamında |
| TD-9 | Konum izni: açıklayıcı ön ekran yok, "Ayarları aç" düğmesi yok; iOS izin metni app.config.ts'te sabit Türkçe (i18n dışı); rota çizgisi beyaz kenarlıksız; src/spike ve config tipleri components/map/types'a bağımlı; no-restricted-imports require()/import() yakalamıyor | Küçük UX ve tutarlılık eksikleri | D | T-22c incelemeleri | Açık |
| TD-10 | OSM atfı her durumda sabit gösteriliyor; Altlık Google, atıf yalnızca OSM verisi (yaya grafı) gösterilirse doğru | Yanlış/gereksiz atıf veya eksik atıf riski | O | T-22c incelemesi; Trello T-22 kartı atfı açıkça istiyor | Açık; yaya grafı haritaya girince metni netleştir |
| TD-11 | Cihazda doğrulanmamış erişilebilirlik varsayımları: harita etiketinin VoiceOver/TalkBack'e ulaşması, Android'de overlay zIndex/elevation'un TalkBack okuma sırasına etkisi, Google işaretçilerinin accessibilityLabel/title'ı okuması, izin penceresi dönüşü, canlı bölge/duyuru çift okuma | Ekran okuyucu davranışı yalnızca kod ve mock'lu testlerle kontrol edildi | O | T-22c incelemeleri (b09f647, 4afbadd) | Kısmen; Android okuma sırası bilinen eksik olarak kabul edildi, konum düğmesi düzeldi, kalan maddeler cihazda elle doğrulanacak (T-51 öncesi zorunlu). Ayrıntı: tablonun altında "TD-11 ayrıntı" |
| TD-12 | Google Maps anahtarları app.config.ts plugin props ile native dosyalara ve herkese açık yapılandırmaya (`expo config --type public`, `Constants.expoConfig`) giriyor; kodun yorumları "pakete girmez" diyor (yanlış); app-config testi yalnızca `extra`'ya bakıyor. Tek gerçek koruma anahtarın Google'da kısıtlanması (Android: paket adı + SHA-1, hepsi: EAS/upload/Play imzası; iOS: bundle ID; yalnızca Maps SDK) | Kısıtlanmamış anahtar kötüye kullanılabilir (kota/fatura) | O | Güvenlik taraması (T-22, 431fa21..12b2dea) | Açık; yorumlar ve test düzeltilecek, anahtarlar oluşturulurken kısıtlama yapılacak |
| TD-13 | Oturum belirteci depolaması (supabase-js + expo-secure-store bağdaştırıcısı) henüz yok; architecture.md §7 "netleşecek" | Kimlik doğrulama kodu gelmeden kapanmalı | D | Güvenlik taraması | Açık; giriş kartında (Sprint 3) kararla |
| TD-14 | npm audit: 20 moderate dev bağımlılıkları dışında da var (expo -> @expo/fingerprint -> minimatch, GHSA-g3hv-75wg-m249 ReDoS); TD-3'te "yalnızca jest zinciri" eksikti. SHA'ya sabit GitHub eylemlerini güncelleyen Dependabot/Renovate tanımı yok. Deep link (`sumru://`) parametre doğrulaması giriş/rota ekranları gelince gerekecek | Derleme aracı riski düşük; eski SHA'lar zamanla eskir | D | Güvenlik taraması | Açık |
| TD-15 | Harita ekranı kalan bulgular (son inceleme 12b2dea): alt alan (etiket kutusu, atıf, __DEV__ noKey) 2x yazı ölçeğinde maxHeight/kaydırmasız, Google logosunu örtebilir; pointerEvents box-none içerik kapsayıcısına verilemiyor, kartlar arası boşlukta dokunuş yutulabilir; Android canlı bölge boş mount'unun gerçekten okuduğu kanıtsız; kalıcı görünür harita etiketi kutusu için tasarım onayı yok; marker etiket yedeği description'ı içermiyor | Düşük etki, hepsi cihaz/tasarım doğrulaması bekliyor | D | T-22c son tur incelemesi (12b2dea) | Açık; TD-11 cihaz testiyle birlikte ele al, etiket kutusunu Figma (T-21) kararına bağla |
| TD-5 | react/react-test-renderer tam sabit (19.3.0) ve `overrides: {react-dom: 19.3.0}` var; react-test-renderer büyük olasılıkla gereksiz (RNTL 14 test-renderer kullanıyor) | SDK yükseltmede kırılgan; sürüm sabitleri elle güncellenmeli | D | T-22a düzeltme incelemesi (d856463) | Açık; SDK yükseltmede react, react-dom override ve react-test-renderer birlikte güncelle, react-test-renderer gerekmiyorsa kaldır |
| TD-16 | Konum düğmesi Google SDK'nın kendi düğmesi: ~40dp (WCAG 2.5.8 AA sağlanıyor; Android 48dp önerisi ve 2.5.5 AAA sağlanmıyor), su rengi zemin üstünde ikon kontrastı 1.4.11 (3:1) sınırında olabilir; etiketi ve dili SDK'ya bağlı | Hareket kısıtlı ve az gören kullanıcı için zor hedef | D | t-22-erisilebilirlik erişilebilirlik denetimi (389a64a) | Açık; kendi 48dp konum düğmemiz (`showsMyLocationButton={false}`), TD-7 yakınlaştırma düğmeleriyle birlikte |

## TD-11 ayrıntı

Android emülatör (Pixel 8, API 35, TalkBack; 7-8 Aralık):
- Okuma sırası: elevation/zIndex'ten değil, Android erişilebilirlik ağacının geometrik sıralamasından (önce top, sonra left, büyük bottom önce) geliyor. Tam ekran harita hep ilk; TalkBack önce haritayı ("Google Map"), sonra başlığı okur.
- Denenen ve işe yaramayan: elevation/zIndex kaldırma, JSX sırası, `experimental_accessibilityOrder`. Bu prop RN 0.88'de `enableAccessibilityOrder` bayrağına bağlı; bayrak varsayılan kapalı (yalnızca Canary'de açık), kapalıyken prop hiçbir şey yapmaz.
- Karar (Cem, 8 Aralık): native bayrak açılmaz, sıra şimdilik kabul. RN yükseltmesinde bayrak varsayılan olduysa yeniden bak; Android'de listede olmayan öğeler ağaçtan çıkar, harita ve işaretçiler listeye eklenmeli.
- "Google Map" / "My Location" etiketleri Google SDK'dan gelir, cihaz diline göre yerelleşmesi beklenir (Türkçe cihazda doğrulanmadı).
- Konum düğmesi durum çubuğu ve üst kartla çakışıyordu; üst overlay yüksekliği `mapPadding.top` olarak verildi (389a64a).
- adb dokunuşları TalkBack'in dokunarak keşfini güvenilir sürmüyor; sıra ve odak yalnızca uiautomator ağacından çıkarıldı.

Cihazda elle doğrulanacaklar (TalkBack ve iPhone'da VoiceOver):
1. İzin penceresi kapanınca odak nereye düşüyor (emülatörde haritaya düştü).
2. İşaretçilerin etiketi okunuyor mu (T-51'de işaretçi gelince).
3. Canlı bölge / iOS duyurusu: izin reddinde uyarı bir kez mi okunuyor.
4. Harita etiketine dokunarak ulaşılıyor mu (`pointerEvents="none"`, TD-15).
5. Açılışta `mapPadding` 0'dan ölçülen değere geçerken harita merkezi ve konum düğmesi zıplıyor mu; gerekirse başlangıç tahmini ver.
6. 2x yazı ölçeği ve yatay modda üst kart (%40 sınır) haritayı ve konum düğmesini nasıl etkiliyor.
7. iOS'ta `mapPadding` ile konum düğmesinin yeri.
