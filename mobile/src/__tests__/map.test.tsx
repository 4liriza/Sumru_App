import { render, screen } from '@testing-library/react-native';

import { SumruMap } from '@/components/map';
import { DEFAULT_REGION } from '@/config/default-region';
import tr from '@/i18n/locales/tr.json';
import { SAMPLE_ROUTE } from '@/spike/sample-route';

// Not: react-native-maps taklittir (src/test/setup.ts). Bu testler "prop doğru geçti"yi sınar;
// harita çizimi, işaretçi erişilebilirliği ve sağlayıcı davranışı cihazda doğrulanmadı.

const mockIsConfigured = jest.fn<boolean, []>();
jest.mock('@/config/maps', () => ({ isGoogleMapsConfigured: () => mockIsConfigured() }));

beforeEach(() => {
  mockIsConfigured.mockReturnValue(false);
});

describe('SumruMap', () => {
  it('bölge verilmezse varsayılan bölgeyi ayar dosyasından alır', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByTestId('mock-map-view').props.initialRegion).toEqual(DEFAULT_REGION);
  });

  it('OpenStreetMap atfını görünür metin olarak gösterir', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByText(tr.map.attribution)).toBeTruthy();
  });

  it('polyline koordinatlarını haritaya iletir', async () => {
    await render(<SumruMap accessibilityLabel="harita" polyline={SAMPLE_ROUTE} />);

    expect(screen.getByTestId('mock-polyline').props.coordinates).toEqual(SAMPLE_ROUTE);
  });

  it('etiketi ayrı accessible öğeye verir; sarmalayıcı ve MapView accessible olmaz', async () => {
    await render(
      <SumruMap accessibilityLabel="harita" accessibilityHint="ipucu" testID="sumru-map" />,
    );

    const label = screen.getByTestId('map-label');
    expect(label.props.accessible).toBe(true);
    expect(label.props.accessibilityLabel).toBe('harita');
    expect(label.props.accessibilityHint).toBe('ipucu');
    expect(label.props.pointerEvents).toBe('none');
    const wrapper = screen.getByTestId('sumru-map');
    expect(wrapper.props.accessible).toBeUndefined();
    expect(wrapper.props.accessibilityLabel).toBeUndefined();
    const mapProps = screen.getByTestId('mock-map-view').props;
    expect(mapProps.accessible).toBeUndefined();
    expect(mapProps.accessibilityLabel).toBeUndefined();
  });

  it('atıf ve anahtar notu en az 2.0 yazı ölçeğine izin verir', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByText(tr.map.attribution).props.maxFontSizeMultiplier).toBeGreaterThanOrEqual(
      2,
    );
    expect(screen.getByText(tr.map.noKey).props.maxFontSizeMultiplier).toBeGreaterThanOrEqual(2);
  });

  it('mapPadding verilmezse sıfır dolgu, verilirse yalnızca verilen kenarları iletir', async () => {
    const { rerender } = await render(<SumruMap accessibilityLabel="harita" />);
    expect(screen.getByTestId('mock-map-view').props.mapPadding).toEqual({
      top: 0,
      right: 0,
      bottom: 0,
      left: 0,
    });

    await rerender(<SumruMap accessibilityLabel="harita" mapPadding={{ top: 120 }} />);
    expect(screen.getByTestId('mock-map-view').props.mapPadding).toEqual({
      top: 120,
      right: 0,
      bottom: 0,
      left: 0,
    });
  });

  it('tek noktalı çizgiyi çizmez', async () => {
    await render(<SumruMap accessibilityLabel="harita" polyline={[SAMPLE_ROUTE[0]]} />);

    expect(screen.queryByTestId('mock-polyline')).toBeNull();
  });

  it('anahtarlı dalda Google sağlayıcısını seçer ve anahtar notunu göstermez', async () => {
    mockIsConfigured.mockReturnValue(true);
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByTestId('mock-map-view').props.provider).toBe('google');
    expect(screen.queryByText(tr.map.noKey)).toBeNull();
  });

  it('anahtarsız dalda sağlayıcıyı zorlamaz ve (geliştirme derlemesinde) not gösterir', async () => {
    await render(<SumruMap accessibilityLabel="harita" />);

    expect(screen.getByTestId('mock-map-view').props.provider).toBeUndefined();
    expect(screen.getByText(tr.map.noKey)).toBeTruthy();
  });

  it('anahtarsız notu üretim derlemesinde (__DEV__ false) göstermez', async () => {
    const original = (globalThis as { __DEV__?: boolean }).__DEV__;
    (globalThis as { __DEV__?: boolean }).__DEV__ = false;
    try {
      await render(<SumruMap accessibilityLabel="harita" />);
      expect(screen.queryByText(tr.map.noKey)).toBeNull();
      expect(screen.getByText(tr.map.attribution)).toBeTruthy();
    } finally {
      (globalThis as { __DEV__?: boolean }).__DEV__ = original;
    }
  });

  it('işaretçileri key, title ve accessibilityLabel (yedek: title) ile eşler, tracksViewChanges kapalıdır', async () => {
    const markers = [
      {
        id: 'a',
        coordinate: { latitude: 1, longitude: 2 },
        title: 'Başlık A',
        accessibilityLabel: 'Etiket A',
      },
      { id: 'b', coordinate: { latitude: 3, longitude: 4 }, title: 'Başlık B' },
    ];
    await render(<SumruMap accessibilityLabel="harita" markers={markers} />);

    const rendered = screen.getAllByTestId('mock-marker');
    expect(rendered).toHaveLength(2);
    expect(rendered[0].props.title).toBe('Başlık A');
    expect(rendered[0].props.accessibilityLabel).toBe('Etiket A');
    expect(rendered[0].props.coordinate).toEqual({ latitude: 1, longitude: 2 });
    expect(rendered[0].props.tracksViewChanges).toBe(false);
    expect(rendered[1].props.title).toBe('Başlık B');
    // Etiket verilmezse title yedeği kullanılır.
    expect(rendered[1].props.accessibilityLabel).toBe('Başlık B');
  });

  it('bölge değişimini yalnızca bölge alanlarıyla onRegionChange a iletir', async () => {
    const onRegionChange = jest.fn();
    await render(<SumruMap accessibilityLabel="harita" onRegionChange={onRegionChange} />);

    const region = { latitude: 1, longitude: 2, latitudeDelta: 0.1, longitudeDelta: 0.2 };
    screen.getByTestId('mock-map-view').props.onRegionChangeComplete({ ...region, ekstra: 1 });

    expect(onRegionChange).toHaveBeenCalledWith(region);
  });
});
