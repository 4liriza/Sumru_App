import Constants from 'expo-constants';
import { Platform } from 'react-native';

type GoogleMapsFlags = Partial<Record<'ios' | 'android', boolean>>;

// app.config.ts, derleme sırasında anahtar tanımlı mı bilgisini extra.googleMapsConfigured içine yazar.
// `extra` içinde yalnızca boolean bayrak bulunur; anahtarın kendisi burada yoktur. Anahtar react-native-maps
// eklentisi props'u ve native dosyalar üzerinden uygulamaya gömülür (Constants.expoConfig.plugins dahil);
// koruma Google Cloud'daki kısıtlamalardır (paket adı + SHA-1 / bundle ID, yalnızca ilgili Maps SDK API'si).
export function isGoogleMapsConfigured(): boolean {
  const flags = Constants.expoConfig?.extra?.googleMapsConfigured as GoogleMapsFlags | undefined;
  if (Platform.OS !== 'ios' && Platform.OS !== 'android') return false;
  return flags?.[Platform.OS] === true;
}
