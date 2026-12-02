import { getLocales } from 'expo-localization';
import { createInstance } from 'i18next';
import { initReactI18next } from 'react-i18next';

import tr from './locales/tr.json';

// Yeni dil eklemek: locales/<dil>.json oluştur ve aşağıdaki kayıt nesnesine bir satır ekle.
const resources = {
  tr: { translation: tr },
};

export const FALLBACK_LANGUAGE = 'tr';

const i18n = createInstance();

const supportedLanguages = Object.keys(resources);

// Cihaz dili desteklenmiyorsa (veya okunamazsa) yedek dile düşer.
export function resolveLanguage(deviceLanguageCode: string | null | undefined): string {
  if (deviceLanguageCode && supportedLanguages.includes(deviceLanguageCode)) {
    return deviceLanguageCode;
  }
  return FALLBACK_LANGUAGE;
}

void i18n.use(initReactI18next).init({
  resources,
  lng: resolveLanguage(getLocales()[0]?.languageCode),
  fallbackLng: FALLBACK_LANGUAGE,
  supportedLngs: supportedLanguages,
  initAsync: false,
  interpolation: { escapeValue: false },
});

export default i18n;
