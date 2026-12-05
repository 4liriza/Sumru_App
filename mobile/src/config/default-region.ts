import type { MapRegion } from '@/components/map/types';

// KTÜ kampüsü merkezi (yaklaşık değer); saha doğrulaması bekliyor.
// Kampüs koordinatı bu ayar dosyası dışında hiçbir yerde sabit tutulmaz;
// ileride ayar/seed verisinden okunacak.
export const DEFAULT_REGION: MapRegion = {
  latitude: 40.995,
  longitude: 39.771,
  latitudeDelta: 0.02,
  longitudeDelta: 0.02,
};
