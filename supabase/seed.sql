-- Tekrar çalıştırılabilir (idempotent) başlangıç kampüs verisi
-- Not: Poligon KTÜ Kanuni Kampüsü için yaklaşık kapsayıcı sınırdır;
-- Burak'ın kesin OSM kampüs poligonu hazır olduğunda bu değer güncellenir.

INSERT INTO public.campuses (slug, name, boundary, center)
VALUES (
  'ktu-kanuni',
  'KTÜ Kanuni Kampüsü',
  extensions.ST_GeomFromText(
    'POLYGON((39.7630 40.9900, 39.7820 40.9900, 39.7820 41.0010, 39.7630 41.0010, 39.7630 40.9900))',
    4326
  ),
  extensions.ST_SetSRID(extensions.ST_MakePoint(39.7710, 40.9950), 4326)
)
ON CONFLICT (slug) DO UPDATE
SET
  name = EXCLUDED.name,
  boundary = EXCLUDED.boundary,
  center = EXCLUDED.center,
  updated_at = NOW();