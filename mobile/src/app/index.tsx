import { StyleSheet, Text, View } from 'react-native';

// TODO(T-22b): bu metinler i18next çeviri dosyasına taşınacak.
const TITLE = 'Sumru';
const SUBTITLE = 'Erişilebilir kampüs ve şehir navigasyonu';

export default function HomeScreen() {
  return (
    <View style={styles.container}>
      <Text accessibilityRole="header" accessibilityLabel={TITLE} style={styles.title}>
        {TITLE}
      </Text>
      <Text accessibilityLabel={SUBTITLE} style={styles.subtitle}>
        {SUBTITLE}
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 24,
    backgroundColor: '#FFFFFF',
  },
  title: {
    fontSize: 32,
    fontWeight: '700',
    color: '#111111',
    textAlign: 'center',
  },
  subtitle: {
    marginTop: 12,
    fontSize: 18,
    color: '#333333',
    textAlign: 'center',
  },
});
