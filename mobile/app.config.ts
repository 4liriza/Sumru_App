import type { ExpoConfig } from 'expo/config';

// Harita anahtarları ortam değişkeninden okunur; yoksa derleme kırılmaz (harita altlığı yüklenmez).
const googleMapsApiKeyIos = process.env.GOOGLE_MAPS_API_KEY_IOS ?? '';
const googleMapsApiKeyAndroid = process.env.GOOGLE_MAPS_API_KEY_ANDROID ?? '';

const config: ExpoConfig = {
  name: 'Sumru',
  slug: 'sumru',
  version: '1.0.0',
  scheme: 'sumru',
  orientation: 'portrait',
  icon: './assets/images/icon.png',
  userInterfaceStyle: 'automatic',
  platforms: ['ios', 'android'],
  ios: {
    bundleIdentifier: 'com.sumru.app',
    config: {
      googleMapsApiKey: googleMapsApiKeyIos,
    },
  },
  android: {
    package: 'com.sumru.app',
    adaptiveIcon: {
      backgroundColor: '#FFFFFF',
      foregroundImage: './assets/images/android-icon-foreground.png',
      backgroundImage: './assets/images/android-icon-background.png',
      monochromeImage: './assets/images/android-icon-monochrome.png',
    },
    config: {
      googleMaps: {
        apiKey: googleMapsApiKeyAndroid,
      },
    },
  },
  plugins: ['expo-router', 'expo-localization'],
  experiments: {
    typedRoutes: true,
  },
};

export default config;
