import type { MapRegion } from '@/components/map/types';

// Yaklaşık değer; saha doğrulaması ve ileride bölge verisinden (veritabanı) okunacak.
// Pilot bölge merkezi (Trabzon); kuruma bağımsız tasarım için başka yerde sabit tutulmaz.
export const DEFAULT_REGION: MapRegion = {
  latitude: 40.995,
  longitude: 39.771,
  latitudeDelta: 0.02,
  longitudeDelta: 0.02,
};
