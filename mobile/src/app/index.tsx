import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  AccessibilityInfo,
  ScrollView,
  type ScrollViewInstance,
  StyleSheet,
  Platform,
  type LayoutChangeEvent,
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
// WCAG 1.4.4: gövde metni %200'e kadar büyüyebilmeli; taşmayı ScrollView + maxHeight karşılar.
const BODY_MAX_FONT_SCALE = 2;
const TITLE_MAX_FONT_SCALE = 1.3;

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
  const scrollRef = useRef<ScrollViewInstance>(null);

  // Üst kartların kapladığı yükseklik kadar harita dolgusu: Google'ın konum düğmesi durum
  // çubuğunun ve kartların altına, görünür ve erişilebilir alana iner.
  const [overlayHeight, setOverlayHeight] = useState(0);
  const handleOverlayLayout = useCallback((e: LayoutChangeEvent) => {
    const next = e.nativeEvent.layout.height;
    setOverlayHeight((prev) => (prev === next ? prev : next));
  }, []);
  const mapPadding = useMemo(() => ({ top: overlayHeight }), [overlayHeight]);

  // Tek duyuru kanalı: iOS'ta announceForAccessibility; Android'de aşağıdaki canlı bölge.
  // Metin ayrıca ekranda görünür (hiçbir bilgi yalnızca sesle verilmez).
  useEffect(() => {
    if (message && Platform.OS === 'ios') AccessibilityInfo.announceForAccessibility(message);
  }, [message]);

  // İçerik kaydırılabilir olduğunda kaydırma çubuğu kısa süre görünür (ipucu).
  const flashScrollbar = useCallback(() => scrollRef.current?.flashScrollIndicators?.(), []);

  return (
    <View style={styles.container}>
      {/* zIndex yalnızca kartları görsel olarak haritanın üstünde tutar; Android okuma sırasını
          değiştirmez (geometrik sıralanır, bkz. tech-debt.md TD-11). */}
      <SafeAreaView
        edges={['top']}
        style={styles.overlay}
        pointerEvents="box-none"
        testID="home-overlay"
        onLayout={handleOverlayLayout}
      >
        <ScrollView
          ref={scrollRef}
          pointerEvents="box-none"
          style={{ maxHeight: height * OVERLAY_MAX_HEIGHT_RATIO }}
          // contentContainer için pointerEvents prop'u yoktur (RN API); kartlar arası boşluk
          // gap yerine kartların marginTop'u ile verilir.
          indicatorStyle="black"
          persistentScrollbar
          onContentSizeChange={flashScrollbar}
        >
          {/* Android'de canlı bölge kapsayıcısı hep bağlı kalır (mesaj yokken yüksekliği 0). */}
          <View accessibilityLiveRegion={Platform.OS === 'android' ? 'polite' : undefined}>
            {message ? (
              <View style={styles.card} accessible>
                <Text maxFontSizeMultiplier={BODY_MAX_FONT_SCALE} style={styles.info}>
                  {message}
                </Text>
              </View>
            ) : null}
          </View>
          <View style={styles.card}>
            <Text
              accessibilityRole="header"
              maxFontSizeMultiplier={TITLE_MAX_FONT_SCALE}
              style={styles.title}
            >
              {t('home.title')}
            </Text>
            <Text maxFontSizeMultiplier={BODY_MAX_FONT_SCALE} style={styles.subtitle}>
              {t('home.subtitle')}
            </Text>
          </View>
        </ScrollView>
      </SafeAreaView>
      <SumruMap
        accessibilityLabel={t('home.mapLabel')}
        polyline={SAMPLE_ROUTE}
        showsUserLocation={locationStatus === 'granted'}
        mapPadding={mapPadding}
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
  card: {
    marginTop: 8,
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
