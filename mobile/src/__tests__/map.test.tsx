import { render, screen, waitFor } from '@testing-library/react-native';
import * as Location from 'expo-location';

import HomeScreen from '@/app/index';
import { SumruMap } from '@/components/map';
import { DEFAULT_REGION } from '@/config/default-region';
import { SAMPLE_ROUTE } from '@/spike/sample-route';
import tr from '@/i18n/locales/tr.json';

const mockedRequest = jest.mocked(Location.requestForegroundPermissionsAsync);
const mockedServices = jest.mocked(Location.hasServicesEnabledAsync);

describe('SumruMap', () => {
  it('bölge verilmezse varsayılan bölgeyi ayar dosyasından alır', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByTestId('mock-map-view').props.initialRegion).toEqual(DEFAULT_REGION);
  });

  it('OpenStreetMap atfını görünür metin olarak gösterir', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByText(tr.map.attribution)).toBeTruthy();
  });

  it('polyline koordinatlarını ve erişilebilirlik etiketini haritaya iletir', async () => {
    await render(<SumruMap accessibilityLabel="harita" polyline={SAMPLE_ROUTE} />);

    expect(screen.getByTestId('mock-polyline').props.coordinates).toEqual(SAMPLE_ROUTE);
    expect(screen.getByTestId('mock-map-view').props.accessibilityLabel).toBe('harita');
  });

  it('tek noktalı çizgiyi çizmez', async () => {
    await render(<SumruMap accessibilityLabel="harita" polyline={[SAMPLE_ROUTE[0]]} />);

    expect(screen.queryByTestId('mock-polyline')).toBeNull();
  });

  it('Google anahtarı yokken sağlayıcıyı zorlamaz ve bilgi metni gösterir', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByTestId('mock-map-view').props.provider).toBeUndefined();
    expect(screen.getByText(tr.map.noKey)).toBeTruthy();
  });
});

describe('HomeScreen haritası', () => {
  beforeEach(() => {
    mockedRequest.mockReset();
    mockedServices.mockReset();
    mockedServices.mockResolvedValue(true);
  });

  it('örnek rotayı ve çeviri dosyasındaki harita etiketini gösterir', async () => {
    mockedRequest.mockResolvedValue({ granted: true } as Location.LocationPermissionResponse);
    await render(<HomeScreen />);

    await waitFor(() =>
      expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(true),
    );
    expect(screen.getByTestId('mock-polyline').props.coordinates).toEqual(SAMPLE_ROUTE);
    expect(screen.getByTestId('mock-map-view').props.accessibilityLabel).toBe(tr.home.mapLabel);
    expect(screen.queryByText(tr.map.location.denied)).toBeNull();
  });

  it('konum izni reddedilince bilgi metni görünür, harita çalışır', async () => {
    mockedRequest.mockResolvedValue({ granted: false } as Location.LocationPermissionResponse);
    await render(<HomeScreen />);

    expect(await screen.findByText(tr.map.location.denied)).toBeTruthy();
    expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(false);
    expect(screen.getByTestId('mock-polyline')).toBeTruthy();
  });

  it('konum servisi kapalıyken bilgi metni görünür', async () => {
    mockedRequest.mockResolvedValue({ granted: true } as Location.LocationPermissionResponse);
    mockedServices.mockResolvedValue(false);
    await render(<HomeScreen />);

    expect(await screen.findByText(tr.map.location.unavailable)).toBeTruthy();
    expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(false);
  });

  it('izin isteği hata verirse çökmez ve bilgi metni gösterir', async () => {
    mockedRequest.mockRejectedValue(new Error('hata'));
    await render(<HomeScreen />);

    expect(await screen.findByText(tr.map.location.unavailable)).toBeTruthy();
  });
});
