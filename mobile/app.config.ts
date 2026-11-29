import type { ExpoConfig } from 'expo/config';

// Harita anahtarları ortam değişkeninden okunur; yoksa derleme kırılmaz (Google sağlayıcısı kapalı kalır).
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
  },
  android: {
    package: 'com.sumru.app',
    adaptiveIcon: {
      backgroundColor: '#FFFFFF',
      foregroundImage: './assets/images/android-icon-foreground.png',
      backgroundImage: './assets/images/android-icon-background.png',
      monochromeImage: './assets/images/android-icon-monochrome.png',
    },
  },
  plugins: [
    'expo-router',
    'expo-localization',
    // Anahtarlar yalnızca bu eklentiye verilir (iOS: GMSServices + Google pod, Android: manifest meta-data).
    // Map ID kullanılmaz.
    [
      'react-native-maps',
      {
        iosGoogleMapsApiKey: googleMapsApiKeyIos,
        androidGoogleMapsApiKey: googleMapsApiKeyAndroid,
      },
    ],
    // Yalnızca ön plan konumu; arka plan, "her zaman" izni ve hareket algılama kapalı.
    [
      'expo-location',
      {
        locationWhenInUsePermission:
          'Sumru, bulunduğunuz yeri haritada göstermek için uygulama açıkken konumunuza erişir. Konumunuz cihazdan ayrılmaz ve arka planda kullanılmaz.',
        locationAlwaysAndWhenInUsePermission: false,
        locationAlwaysPermission: false,
        motionUsagePermission: false,
        isIosBackgroundLocationEnabled: false,
        isAndroidBackgroundLocationEnabled: false,
        isAndroidForegroundServiceEnabled: false,
      },
    ],
  ],
  extra: {
    // Yalnızca "anahtar var mı" bilgisi; anahtarın kendisi pakete girmez.
    googleMapsConfigured: {
      ios: googleMapsApiKeyIos !== '',
      android: googleMapsApiKeyAndroid !== '',
    },
  },
  experiments: {
    typedRoutes: true,
  },
};

export default config;
