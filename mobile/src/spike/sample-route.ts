// ÖRNEK/SAHTE VERİ (spike): T-51 ve rota ekranında silinecek. Gerçek rota değildir.
import { DEFAULT_REGION } from '@/config/default-region';
import type { MapCoordinate } from '@/components/map/types';

const OFFSETS: readonly (readonly [number, number])[] = [
  [-0.003, -0.004],
  [-0.0015, -0.002],
  [0, -0.0005],
  [0.0015, 0.0015],
  [0.003, 0.0035],
];

export const SAMPLE_ROUTE: readonly MapCoordinate[] = OFFSETS.map(([dLat, dLng]) => ({
  latitude: DEFAULT_REGION.latitude + dLat,
  longitude: DEFAULT_REGION.longitude + dLng,
}));
