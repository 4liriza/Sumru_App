import { render, screen, waitFor } from '@testing-library/react-native';
import * as Location from 'expo-location';
import { AccessibilityInfo } from 'react-native';

import HomeScreen from '@/app/index';
import tr from '@/i18n/locales/tr.json';
import { SAMPLE_ROUTE } from '@/spike/sample-route';

// Not: expo-location, harita ve AccessibilityInfo taklittir. Testler "doğru prop/çağrı yapıldı"yı
// sınar; ekran okuyucunun gerçekte ne okuduğu ve okuma sırası cihazda doğrulanmadı.

const getPermission = jest.mocked(Location.getForegroundPermissionsAsync);
const requestPermission = jest.mocked(Location.requestForegroundPermissionsAsync);
const servicesEnabled = jest.mocked(Location.hasServicesEnabledAsync);
const response = (granted: boolean, status = granted ? 'granted' : 'denied', canAskAgain = true) =>
  ({ granted, status, canAskAgain }) as Location.LocationPermissionResponse;

let announce: jest.SpyInstance;

beforeEach(() => {
  getPermission.mockReset();
  requestPermission.mockReset();
  servicesEnabled.mockReset();
  getPermission.mockResolvedValue(response(true));
  servicesEnabled.mockResolvedValue(true);
  announce = jest.spyOn(AccessibilityInfo, 'announceForAccessibility').mockImplementation(() => {});
});

describe('HomeScreen', () => {
  it('başlığı başlık rolüyle ve çeviri dosyasındaki metinle gösterir', async () => {
    await render(<HomeScreen />);

    const header = screen.getByRole('header');
    expect(header).toBeTruthy();
    expect(screen.getByText(tr.home.title)).toBe(header);
  });

  it('alt başlığı çeviri dosyasındaki metinle gösterir', async () => {
    await render(<HomeScreen />);

    expect(screen.getByText(tr.home.subtitle)).toBeTruthy();
  });

  it('örnek rotayı ve çeviri dosyasındaki harita etiketini gösterir, izin varsa konumu açar', async () => {
    await render(<HomeScreen />);

    await waitFor(() =>
      expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(true),
    );
    expect(screen.getByTestId('mock-polyline').props.coordinates).toEqual(SAMPLE_ROUTE);
    expect(screen.getByLabelText(tr.home.mapLabel)).toBeTruthy();
    expect(screen.queryByText(tr.map.location.denied)).toBeNull();
    expect(announce).not.toHaveBeenCalled();
  });

  it('izin reddedilince role=alert metni görünür, duyurulur ve harita çalışır', async () => {
    getPermission.mockResolvedValue(response(false, 'denied', false));
    await render(<HomeScreen />);

    const alert = await screen.findByRole('alert', { name: tr.map.location.denied });
    expect(alert).toBeTruthy();
    expect(screen.getByText(tr.map.location.denied)).toBeTruthy();
    expect(announce).toHaveBeenCalledWith(tr.map.location.denied);
    expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(false);
    expect(screen.getByTestId('mock-polyline')).toBeTruthy();
    expect(requestPermission).not.toHaveBeenCalled();
  });

  it('konum servisi kapalıyken eylem söyleyen ayrı metni gösterir ve duyurur', async () => {
    servicesEnabled.mockResolvedValue(false);
    await render(<HomeScreen />);

    expect(await screen.findByText(tr.map.location.servicesDisabled)).toBeTruthy();
    expect(screen.queryByText(tr.map.location.error)).toBeNull();
    expect(announce).toHaveBeenCalledWith(tr.map.location.servicesDisabled);
    expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(false);
  });

  it('izin sorgusu hata verirse çökmez, hata metnini gösterir ve duyurur', async () => {
    getPermission.mockRejectedValue(new Error('hata'));
    await render(<HomeScreen />);

    expect(await screen.findByText(tr.map.location.error)).toBeTruthy();
    expect(screen.queryByText(tr.map.location.servicesDisabled)).toBeNull();
    expect(announce).toHaveBeenCalledWith(tr.map.location.error);
  });
});
