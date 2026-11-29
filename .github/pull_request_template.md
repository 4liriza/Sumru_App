## Özet

<!-- Ne değişti ve neden? İlgili Trello kartının linki: -->

## Nasıl doğrulandı

<!-- Çalıştırdığın komutlar, denediğin senaryolar. -->

## Doğrulanmayanlar

<!-- Cihazda denenmeyenler, bilinen riskler, sonraya bırakılanlar. Yoksa "yok" yaz. -->

## Kontrol listesi

- [ ] PR tek amaçlı ve küçük; başkasının klasörüne dokunmuyor (dokunuyorsa sahibi haberdar)
- [ ] Commit mesajları `T-<Trello kart no>: kısa açıklama` biçiminde; Co-Authored-By veya bot imzası yok
- [ ] Gizli anahtar, token veya `.env` yok; yeni ortam değişkeni `.env.example`'a eklendi
- [ ] Kritik mantık testli; lint, tip kontrolü ve testler yerelde geçti
- [ ] Kullanıcıya görünen metinler çeviri dosyasında; KTÜ'ye özgü sabit değer yok
- [ ] Arayüz değiştiyse: ekran okuyucu etiketi, en az 44×44 pt dokunma alanı, 4.5:1 kontrast, bilgi yalnızca renk veya sesle verilmiyor
- [ ] Yeni bağımlılık varsa gerekçesi yazıldı
- [ ] Veritabanı değiştiyse: migration dosyası var, RLS etkisi belirtildi
