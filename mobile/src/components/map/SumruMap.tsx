import { useTranslation } from 'react-i18next';
import { StyleSheet, Text, View } from 'react-native';
import MapView, { Marker, Polyline, PROVIDER_GOOGLE } from 'react-native-maps';
import { SafeAreaView } from 'react-native-safe-area-context';

import { DEFAULT_REGION } from '@/config/default-region';
import { isGoogleMapsConfigured } from '@/config/maps';

import type { SumruMapProps } from './types';

const ROUTE_COLOR = '#0B4FA0';
const ROUTE_WIDTH = 6;

// Uygulamada react-native-maps'e dokunan TEK dosya (ESLint ile zorunlu).
export function SumruMap({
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

  return (
    <View style={styles.container} testID={testID}>
      <MapView
        style={styles.map}
        // Anahtar yokken Google sağlayıcısı istenirse iOS'ta native çökme olur; bu yüzden koşullu.
        provider={googleConfigured ? PROVIDER_GOOGLE : undefined}
        initialRegion={initialRegion}
        showsUserLocation={showsUserLocation}
        toolbarEnabled={false}
        accessible
        accessibilityLabel={accessibilityLabel}
        accessibilityHint={accessibilityHint}
        onRegionChangeComplete={(region) =>
          onRegionChange?.({
            latitude: region.latitude,
            longitude: region.longitude,
            latitudeDelta: region.latitudeDelta,
            longitudeDelta: region.longitudeDelta,
          })
        }
      >
        {polyline && polyline.length >= 2 ? (
          <Polyline
            coordinates={polyline.map((c) => ({ latitude: c.latitude, longitude: c.longitude }))}
            strokeColor={ROUTE_COLOR}
            strokeWidth={ROUTE_WIDTH}
          />
        ) : null}
        {markers?.map((m) => (
          <Marker
            key={m.id}
            coordinate={m.coordinate}
            title={m.title}
            description={m.description}
          />
        ))}
      </MapView>
      {googleConfigured ? null : (
        <View style={styles.noKey} accessibilityRole="alert">
          <Text style={styles.overlayText}>{t('map.noKey')}</Text>
        </View>
      )}
      <SafeAreaView edges={['bottom']} style={styles.attributionArea} pointerEvents="none">
        <Text style={[styles.overlayText, styles.attribution]}>{t('map.attribution')}</Text>
      </SafeAreaView>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  map: { ...StyleSheet.absoluteFill },
  noKey: {
    position: 'absolute',
    left: 12,
    right: 12,
    bottom: 64,
    padding: 8,
    borderRadius: 6,
    backgroundColor: '#FFFFFF',
  },
  attributionArea: {
    position: 'absolute',
    right: 0,
    bottom: 0,
    alignItems: 'flex-end',
  },
  attribution: {
    marginRight: 8,
    marginBottom: 8,
    paddingHorizontal: 6,
    paddingVertical: 2,
    backgroundColor: '#FFFFFF',
  },
  overlayText: {
    fontSize: 12,
    color: '#111111',
  },
});
