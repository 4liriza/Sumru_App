import Constants from 'expo-constants';
import { Platform } from 'react-native';

type GoogleMapsFlags = Partial<Record<'ios' | 'android', boolean>>;

// app.config.ts, derleme sırasında anahtar tanımlı mı bilgisini extra.googleMapsConfigured içine yazar.
// Anahtarın kendisi pakete girmez (yalnızca native yapılandırmaya gider).
export function isGoogleMapsConfigured(): boolean {
  const flags = Constants.expoConfig?.extra?.googleMapsConfigured as GoogleMapsFlags | undefined;
  if (Platform.OS !== 'ios' && Platform.OS !== 'android') return false;
  return flags?.[Platform.OS] === true;
}
