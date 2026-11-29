import { useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import {
  AccessibilityInfo,
  ScrollView,
  StyleSheet,
  Text,
  useWindowDimensions,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { SumruMap } from '@/components/map';
import { useForegroundLocationStatus } from '@/location/useForegroundLocationStatus';
import type { LocationStatus } from '@/location/useForegroundLocationStatus';
import { SAMPLE_ROUTE } from '@/spike/sample-route';

const OVERLAY_MAX_HEIGHT_RATIO = 0.4;

function locationMessageKey(status: LocationStatus) {
  if (status === 'denied') return 'map.location.denied';
  if (status === 'servicesDisabled') return 'map.location.servicesDisabled';
  if (status === 'error') return 'map.location.error';
  return null;
}

export default function HomeScreen() {
  const { t } = useTranslation();
  const { height } = useWindowDimensions();
  const locationStatus = useForegroundLocationStatus();

  const messageKey = locationMessageKey(locationStatus);
  const message = messageKey ? t(messageKey) : null;

  // Durum değişimi sesli duyurulur; metin ayrıca ekranda görünür (yalnızca sesle verilmez).
  useEffect(() => {
    if (message) AccessibilityInfo.announceForAccessibility(message);
  }, [message]);

  return (
    <View style={styles.container}>
      {/* Okuma sırası: önce başlık/durum, sonra harita. Görsel üstte kalması için zIndex/elevation. */}
      <SafeAreaView edges={['top']} style={styles.overlay} pointerEvents="box-none">
        <ScrollView
          style={{ maxHeight: height * OVERLAY_MAX_HEIGHT_RATIO }}
          contentContainerStyle={styles.overlayContent}
        >
          <View style={styles.card}>
            <Text accessibilityRole="header" maxFontSizeMultiplier={1.3} style={styles.title}>
              {t('home.title')}
            </Text>
            <Text maxFontSizeMultiplier={1.5} style={styles.subtitle}>
              {t('home.subtitle')}
            </Text>
          </View>
          {/* Android'de canlı bölge kapsayıcısı hep bağlı kalır; yalnızca içindeki metin değişir. */}
          <View accessibilityLiveRegion="polite">
            {message ? (
              <View style={styles.card} accessible accessibilityRole="alert">
                <Text maxFontSizeMultiplier={1.5} style={styles.info}>
                  {message}
                </Text>
              </View>
            ) : null}
          </View>
        </ScrollView>
      </SafeAreaView>
      <SumruMap
        accessibilityLabel={t('home.mapLabel')}
        polyline={SAMPLE_ROUTE}
        showsUserLocation={locationStatus === 'granted'}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#FFFFFF',
  },
  overlay: {
    position: 'absolute',
    top: 0,
    left: 0,
    right: 0,
    zIndex: 2,
    elevation: 2,
    paddingHorizontal: 12,
  },
  overlayContent: {
    gap: 8,
  },
  card: {
    padding: 12,
    borderRadius: 8,
    backgroundColor: '#FFFFFF',
  },
  title: {
    fontSize: 24,
    fontWeight: '700',
    color: '#111111',
  },
  subtitle: {
    marginTop: 4,
    fontSize: 16,
    color: '#333333',
  },
  info: {
    fontSize: 16,
    color: '#111111',
  },
});
