type MapsConfigModule = typeof import('@/config/maps');

function loadWith(extra: unknown, os: 'ios' | 'android' | 'web'): MapsConfigModule {
  let loaded: MapsConfigModule | undefined;
  jest.isolateModules(() => {
    jest.doMock('expo-constants', () => ({
      __esModule: true,
      default: { expoConfig: { extra } },
    }));
    jest.doMock('react-native', () => ({ Platform: { OS: os } }));
    loaded = jest.requireActual('@/config/maps');
  });
  if (!loaded) throw new Error('yüklenemedi');
  return loaded;
}

describe('isGoogleMapsConfigured', () => {
  it('platformun bayrağı true ise true döner', () => {
    const extra = { googleMapsConfigured: { ios: true, android: false } };
    expect(loadWith(extra, 'ios').isGoogleMapsConfigured()).toBe(true);
    expect(loadWith(extra, 'android').isGoogleMapsConfigured()).toBe(false);
  });

  it('extra yoksa veya platform desteklenmiyorsa false döner', () => {
    expect(loadWith(undefined, 'ios').isGoogleMapsConfigured()).toBe(false);
    expect(loadWith({ googleMapsConfigured: { ios: true } }, 'web').isGoogleMapsConfigured()).toBe(
      false,
    );
  });
});
