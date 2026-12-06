import type { ExpoConfig } from 'expo/config';

// Harita anahtarları ortam değişkeninden okunur; yoksa derleme kırılmaz (Google sağlayıcısı kapalı kalır).
// Bunlar Google Maps istemci anahtarlarıdır ve uygulamaya gömülür: react-native-maps eklentisinin props'u olarak
// genel yapılandırma çıktısında (plugins) ve native dosyalarda (Android manifest, iOS Info.plist/AppDelegate) yer alır.
// Asıl koruma anahtarın Google Cloud'da kısıtlanmasıdır (Android: paket adı + SHA-1, iOS: bundle ID,
// her ikisi yalnızca ilgili Maps SDK API'siyle). Anahtar repoya veya gizli kanallara konmaz, ancak pakette görünür.
const googleMapsApiKeyIos = process.env.GOOGLE_MAPS_API_KEY_IOS ?? '';
const googleMapsApiKeyAndroid = process.env.GOOGLE_MAPS_API_KEY_ANDROID ?? '';

const config: ExpoConfig = {
  name: 'Sumru',
  slug: 'sumru',
  owner: 'cemonats-team',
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
    // Anahtarlar yalnızca bu eklentiye verilir (iOS: GMSServices + Google pod, Android: manifest meta-data);
    // bu nedenle eklenti props'u olarak yapılandırma çıktısında ve native dosyalarda görünür (bkz. dosya başı notu).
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
    // `extra` içine yalnızca "anahtar var mı" bayrağı (boolean) yazılır; anahtarın kendisi buraya konmaz.
    // Anahtar yine de plugins props'unda ve native dosyalarda bulunur.
    googleMapsConfigured: {
      ios: googleMapsApiKeyIos !== '',
      android: googleMapsApiKeyAndroid !== '',
    },
    // EAS proje kimliği; gizli değil.
    eas: { projectId: '8e7cc0ab-1415-41e6-97e4-d6132dd306d6' },
  },
  experiments: {
    typedRoutes: true,
  },
};

export default config;
