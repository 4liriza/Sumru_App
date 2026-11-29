// Tüm testlerde i18n başlatılmış olsun.
import '@/i18n';

// Native modüller testlerde taklit edilir; cihazda çizim burada doğrulanmaz.
jest.mock('react-native-maps', () => {
  const { createElement } = jest.requireActual<typeof import('react')>('react');
  const { View } = jest.requireActual<typeof import('react-native')>('react-native');
  const make = (testID: string) => {
    const Mock = (props: Record<string, unknown>) => createElement(View, { testID, ...props });
    Mock.displayName = testID;
    return Mock;
  };
  return {
    __esModule: true,
    default: make('mock-map-view'),
    Polyline: make('mock-polyline'),
    Marker: make('mock-marker'),
    PROVIDER_GOOGLE: 'google',
  };
});

jest.mock('expo-location', () => ({
  PermissionStatus: { UNDETERMINED: 'undetermined', GRANTED: 'granted', DENIED: 'denied' },
  getForegroundPermissionsAsync: jest.fn(async () => ({
    granted: true,
    status: 'granted',
    canAskAgain: true,
  })),
  requestForegroundPermissionsAsync: jest.fn(async () => ({
    granted: true,
    status: 'granted',
    canAskAgain: true,
  })),
  hasServicesEnabledAsync: jest.fn(async () => true),
}));
