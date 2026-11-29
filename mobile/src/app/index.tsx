import { useTranslation } from 'react-i18next';
import { StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { SumruMap } from '@/components/map';
import { useForegroundLocationStatus } from '@/location/useForegroundLocationStatus';
import { SAMPLE_ROUTE } from '@/spike/sample-route';

export default function HomeScreen() {
  const { t } = useTranslation();
  const locationStatus = useForegroundLocationStatus();

  return (
    <View style={styles.container}>
      <SumruMap
        accessibilityLabel={t('home.mapLabel')}
        accessibilityHint={t('home.mapHint')}
        polyline={SAMPLE_ROUTE}
        showsUserLocation={locationStatus === 'granted'}
      />
      <SafeAreaView edges={['top']} style={styles.overlay} pointerEvents="box-none">
        <View style={styles.card}>
          <Text accessibilityRole="header" style={styles.title}>
            {t('home.title')}
          </Text>
          <Text style={styles.subtitle}>{t('home.subtitle')}</Text>
        </View>
        {locationStatus === 'denied' || locationStatus === 'unavailable' ? (
          <View style={styles.card} accessibilityRole="alert" accessibilityLiveRegion="polite">
            <Text style={styles.info}>{t(`map.location.${locationStatus}`)}</Text>
          </View>
        ) : null}
      </SafeAreaView>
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
    paddingHorizontal: 12,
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
