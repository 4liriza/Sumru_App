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
const OVERLAY_MAX_FONT_SCALE = 1.5;

// Uygulamada react-native-maps'e dokunan TEK dosya (ESLint ile zorunlu).
function SumruMapComponent({
  accessibilityLabel,
  accessibilityHint,
  initialRegion = DEFAULT_REGION,
  polyline,
  markers,
  showsUserLocation = false,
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

  const markerElements = useMemo(
    () =>
      markers?.map((m) => (
        <Marker
          key={m.id}
          coordinate={m.coordinate}
          title={m.title}
          description={m.description}
          accessibilityLabel={m.accessibilityLabel}
          tracksViewChanges={false}
        />
      )),
    [markers],
  );

  return (
    // Etiket sarmalayıcıda; MapView'a accessible verilmez (işaretçilere erişim kapanırdı).
    <View
      style={styles.container}
      testID={testID}
      accessibilityLabel={accessibilityLabel}
      accessibilityHint={accessibilityHint}
    >
      <MapView
        style={styles.map}
        // Anahtar yokken Google sağlayıcısı istenirse iOS'ta native çökme olur; bu yüzden koşullu.
        provider={googleConfigured ? PROVIDER_GOOGLE : undefined}
        initialRegion={initialRegion}
        showsUserLocation={showsUserLocation}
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
      <SafeAreaView edges={['bottom']} style={styles.bottomArea} pointerEvents="none">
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
    flexDirection: 'column',
    gap: 8,
    paddingHorizontal: 8,
    paddingBottom: 8,
  },
  noKey: {
    alignSelf: 'stretch',
    padding: 8,
    borderRadius: 6,
    backgroundColor: '#FFFFFF',
  },
  attribution: {
    alignSelf: 'flex-end',
    paddingHorizontal: 6,
    paddingVertical: 2,
    backgroundColor: '#FFFFFF',
  },
  overlayText: {
    fontSize: 14,
    color: '#111111',
  },
});
