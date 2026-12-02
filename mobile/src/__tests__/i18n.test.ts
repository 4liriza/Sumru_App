import tr from '@/i18n/locales/tr.json';

type I18nModule = typeof import('@/i18n');

// Her testte modülü taze yükler; cihaz dili isteğe göre taklit edilir.
function loadI18n(deviceLanguageCode: string | undefined): I18nModule {
  let loaded: I18nModule | undefined;
  jest.isolateModules(() => {
    jest.doMock('expo-localization', () => ({
      getLocales: () => (deviceLanguageCode ? [{ languageCode: deviceLanguageCode }] : []),
    }));
    loaded = jest.requireActual('@/i18n');
  });
  if (!loaded) throw new Error('i18n yüklenemedi');
  return loaded;
}

describe('i18n', () => {
  it('desteklenmeyen dil kodunu Türkçeye düşürür', () => {
    const { resolveLanguage } = loadI18n('tr');

    expect(resolveLanguage('tr')).toBe('tr');
    expect(resolveLanguage('de')).toBe('tr');
    expect(resolveLanguage(null)).toBe('tr');
    expect(resolveLanguage(undefined)).toBe('tr');
  });

  it('cihaz dili desteklenmiyorsa Türkçe metinleri döndürür', () => {
    const { default: i18n } = loadI18n('de');

    expect(i18n.language).toBe('tr');
    expect(i18n.t('home.title')).toBe(tr.home.title);
  });

  it('cihaz dili okunamazsa Türkçeye düşer', () => {
    const { default: i18n } = loadI18n(undefined);

    expect(i18n.language).toBe('tr');
  });
});
