import * as Location from 'expo-location';
import { useEffect, useState } from 'react';

export type LocationStatus = 'pending' | 'granted' | 'denied' | 'unavailable';

// Yalnızca ön plan izni ister (arka plan YOK). Konum değeri okunmaz/saklanmaz/loglanmaz;
// harita kendi mavi noktasını izin verilince gösterir.
export function useForegroundLocationStatus(): LocationStatus {
  const [status, setStatus] = useState<LocationStatus>('pending');

  useEffect(() => {
    let active = true;

    async function check() {
      try {
        const permission = await Location.requestForegroundPermissionsAsync();
        if (!permission.granted) {
          if (active) setStatus('denied');
          return;
        }
        const servicesEnabled = await Location.hasServicesEnabledAsync();
        if (active) setStatus(servicesEnabled ? 'granted' : 'unavailable');
      } catch {
        if (active) setStatus('unavailable');
      }
    }

    void check();
    return () => {
      active = false;
    };
  }, []);

  return status;
}
