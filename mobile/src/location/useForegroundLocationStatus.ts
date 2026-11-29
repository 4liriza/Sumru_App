import * as Location from 'expo-location';
import { useEffect, useRef, useState } from 'react';
import { AppState } from 'react-native';

export type LocationStatus = 'pending' | 'granted' | 'denied' | 'servicesDisabled' | 'error';

// Yalnızca ön plan izni ister (arka plan YOK). Konum değeri okunmaz/saklanmaz/loglanmaz;
// harita kendi mavi noktasını izin verilince gösterir.
async function resolveStatus(): Promise<LocationStatus> {
  try {
    let permission = await Location.getForegroundPermissionsAsync();
    // Yalnızca hiç sorulmamışsa ve tekrar sorulabiliyorsa sistem penceresi açılır.
    if (permission.status === Location.PermissionStatus.UNDETERMINED && permission.canAskAgain) {
      permission = await Location.requestForegroundPermissionsAsync();
    }
    if (!permission.granted) return 'denied';
    const servicesEnabled = await Location.hasServicesEnabledAsync();
    return servicesEnabled ? 'granted' : 'servicesDisabled';
  } catch {
    return 'error';
  }
}

export function useForegroundLocationStatus(): LocationStatus {
  const [status, setStatus] = useState<LocationStatus>('pending');
  // Sürmekte olan kontrolü paylaşır: StrictMode çift effect'inde veya hızlı AppState
  // geçişlerinde tek izin isteği çıkar.
  const inFlight = useRef<Promise<LocationStatus> | null>(null);

  useEffect(() => {
    let active = true;

    function refresh() {
      inFlight.current ??= resolveStatus().finally(() => {
        inFlight.current = null;
      });
      void inFlight.current.then((next) => {
        if (active) setStatus(next);
      });
    }

    refresh();
    // Kullanıcı ayarlardan dönünce izin/servis durumu yenilenir.
    const subscription = AppState.addEventListener('change', (state) => {
      if (state === 'active') refresh();
    });

    return () => {
      active = false;
      subscription.remove();
    };
  }, []);

  return status;
}
