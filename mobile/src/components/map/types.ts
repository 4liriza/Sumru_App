// Harita sarmalayıcısının genel arayüzü. react-native-maps tiplerini dışarı sızdırmaz;
// altlık (ör. MapLibre) değişirse yalnızca SumruMap.tsx değişir.

export interface MapCoordinate {
  latitude: number;
  longitude: number;
}

export interface MapRegion extends MapCoordinate {
  latitudeDelta: number;
  longitudeDelta: number;
}

export interface MapMarkerData {
  id: string;
  coordinate: MapCoordinate;
  title?: string;
  description?: string;
}

export interface SumruMapProps {
  /** Ekran okuyucu için haritanın açıklaması (çeviri dosyasından gelmeli). */
  accessibilityLabel: string;
  accessibilityHint?: string;
  /** Başlangıç bölgesi; verilmezse src/config/default-region.ts kullanılır. */
  initialRegion?: MapRegion;
  /** Rota çizgisi koordinatları (en az 2 nokta ise çizilir). */
  polyline?: readonly MapCoordinate[];
  markers?: readonly MapMarkerData[];
  /** Yalnızca konum izni verilmişse true yapılmalıdır. */
  showsUserLocation?: boolean;
  /** Kullanıcı haritayı kaydırmayı/yakınlaştırmayı bitirdiğinde çağrılır. */
  onRegionChange?: (region: MapRegion) => void;
  testID?: string;
}
