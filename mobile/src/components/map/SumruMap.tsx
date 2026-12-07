import { memo, useCallback, useMemo } from 'react';
import { useTranslation } from 'react-i18next';
import { StyleSheet, Text, View } from 'react-native';
import MapView, { Marker, Polyline, PROVIDER_GOOGLE } from 'react-native-maps';
import { SafeAreaView } from 'react-native-safe-area-context';

import { DEFAULT_REGION } from '@/config/default-region';
import { isGoogleMapsConfigured } from '@/config/maps';

import type { SumruMapProps } from './types';

const ROUTE_COLOR = '#0B4FA0';
const ROUTE_WIDTH = 6;
// WCAG 1.4.4: metin %200'e kadar büyüyebilmeli.
const OVERLAY_MAX_FONT_SCALE = 2;

// Uygulamada react-native-maps'e dokunan TEK dosya (ESLint ile zorunlu).
function SumruMapComponent({
  accessibilityLabel,
  accessibilityHint,
  initialRegion = DEFAULT_REGION,
  polyline,
  markers,
  showsUserLocation = false,
  mapPadding,
  onRegionChange,
  testID,
}: SumruMapProps) {
  const { t } = useTranslation();
  const googleConfigured = isGoogleMapsConfigured();

  const handleRegionChangeComplete = useCallback(
    (region: {
      latitude: number;
      longitude: number;
      latitudeDelta: number;
      longitudeDelta: number;
    }) =>
      onRegionChange?.({
        latitude: region.latitude,
        longitude: region.longitude,
        latitudeDelta: region.latitudeDelta,
        longitudeDelta: region.longitudeDelta,
      }),
    [onRegionChange],
  );

  const polylineCoordinates = useMemo(
    () =>
      polyline && polyline.length >= 2
        ? polyline.map((c) => ({ latitude: c.latitude, longitude: c.longitude }))
        : null,
    [polyline],
  );

  const nativeMapPadding = useMemo(
    () => ({
      top: mapPadding?.top ?? 0,
      right: mapPadding?.right ?? 0,
      bottom: mapPadding?.bottom ?? 0,
      left: mapPadding?.left ?? 0,
    }),
    [mapPadding?.top, mapPadding?.right, mapPadding?.bottom, mapPadding?.left],
  );

  const markerElements = useMemo(
    () =>
      markers?.map((m) => (
        <Marker
          key={m.id}
          coordinate={m.coordinate}
          title={m.title}
          description={m.description}
          accessibilityLabel={m.accessibilityLabel ?? m.title}
          tracksViewChanges={false}
        />
      )),
    [markers],
  );

  return (
    <View style={styles.container} testID={testID}>
      {/*
        Okuma sırası: harita açıklaması, atıf, sonra harita. Etiket MapView'a/sarmalayıcıya
        verilmez (işaretçilere erişim kapanırdı); ayrı, görünür kısa bir öğede durur.
        Görsel olarak haritanın üstünde kalması için zIndex/elevation kullanılır.
      */}
      <SafeAreaView edges={['bottom']} style={styles.bottomArea} pointerEvents="none">
        <View
          accessible
          accessibilityRole="text"
          accessibilityLabel={accessibilityLabel}
          accessibilityHint={accessibilityHint}
          pointerEvents="none"
          style={styles.caption}
          testID="map-label"
        >
          <Text maxFontSizeMultiplier={OVERLAY_MAX_FONT_SCALE} style={styles.overlayText}>
            {accessibilityLabel}
          </Text>
        </View>
        {__DEV__ && !googleConfigured ? (
          <View style={styles.noKey} accessible accessibilityRole="alert">
            <Text maxFontSizeMultiplier={OVERLAY_MAX_FONT_SCALE} style={styles.overlayText}>
              {t('map.noKey')}
            </Text>
          </View>
        ) : null}
        <Text
          maxFontSizeMultiplier={OVERLAY_MAX_FONT_SCALE}
          style={[styles.overlayText, styles.attribution]}
        >
          {t('map.attribution')}
        </Text>
      </SafeAreaView>
      <MapView
        style={styles.map}
        // Anahtar yokken Google sağlayıcısı istenirse iOS'ta native çökme olur; bu yüzden koşullu.
        provider={googleConfigured ? PROVIDER_GOOGLE : undefined}
        initialRegion={initialRegion}
        showsUserLocation={showsUserLocation}
        mapPadding={nativeMapPadding}
        toolbarEnabled={false}
        onRegionChangeComplete={handleRegionChangeComplete}
      >
        {polylineCoordinates ? (
          <Polyline
            coordinates={polylineCoordinates}
            strokeColor={ROUTE_COLOR}
            strokeWidth={ROUTE_WIDTH}
          />
        ) : null}
        {markerElements}
      </MapView>
    </View>
  );
}

export const SumruMap = memo(SumruMapComponent);

const styles = StyleSheet.create({
  container: { flex: 1 },
  map: { ...StyleSheet.absoluteFill },
  bottomArea: {
    position: 'absolute',
    left: 0,
    right: 0,
    bottom: 0,
    zIndex: 1,
    elevation: 1,
    flexDirection: 'column',
    paddingHorizontal: 8,
    paddingBottom: 8,
  },
  caption: {
    alignSelf: 'flex-start',
    padding: 6,
    borderRadius: 6,
    backgroundColor: '#FFFFFF',
  },
  noKey: {
    alignSelf: 'stretch',
    marginTop: 8,
    padding: 8,
    borderRadius: 6,
    backgroundColor: '#FFFFFF',
  },
  attribution: {
    alignSelf: 'flex-end',
    marginTop: 8,
    paddingHorizontal: 6,
    paddingVertical: 2,
    backgroundColor: '#FFFFFF',
  },
  overlayText: {
    fontSize: 14,
    color: '#111111',
  },
});
