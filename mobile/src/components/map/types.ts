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

export interface MapEdgePadding {
  top: number;
  right: number;
  bottom: number;
  left: number;
}

export interface MapMarkerData {
  id: string;
  coordinate: MapCoordinate;
  title?: string;
  description?: string;
  /** Ekran okuyucu etiketi (çeviri dosyasından gelmeli); verilmezse title kullanılır. */
  accessibilityLabel?: string;
}

export interface SumruMapProps {
  /**
   * Haritanın açıklaması (çeviri dosyasından gelmeli). Haritadan önce gelen, görünür kısa bir
   * `accessible` öğede hem gösterilir hem okunur; MapView'a verilmez, işaretçiler erişilebilir kalır.
   */
  accessibilityLabel: string;
  accessibilityHint?: string;
  /** Başlangıç bölgesi; verilmezse src/config/default-region.ts kullanılır. */
  initialRegion?: MapRegion;
  /** Rota çizgisi koordinatları (en az 2 nokta ise çizilir). */
  polyline?: readonly MapCoordinate[];
  markers?: readonly MapMarkerData[];
  /**
   * Harita denetimlerinin (ör. konum düğmesi) kaplanmaması için kenar dolgusu (pt). Üstte duran
   * kartların yüksekliği buradan verilir; verilmeyen kenar 0 kabul edilir.
   */
  mapPadding?: Partial<MapEdgePadding>;
  /** Yalnızca konum izni verilmişse true yapılmalıdır. */
  showsUserLocation?: boolean;
  /** Kullanıcı haritayı kaydırmayı/yakınlaştırmayı bitirdiğinde çağrılır. */
  onRegionChange?: (region: MapRegion) => void;
  testID?: string;
}
