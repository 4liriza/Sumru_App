import { act, render, screen, waitFor } from '@testing-library/react-native';
import * as Location from 'expo-location';
import { AccessibilityInfo, Platform } from 'react-native';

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

type Json = { type: string; props: Record<string, unknown>; children: unknown };
function childNodes(node: Json): Json[] {
  return Array.isArray(node.children)
    ? (node.children.filter((c) => typeof c !== 'string') as Json[])
    : [];
}
function findNode(root: unknown, pred: (n: Json) => boolean): Json | null {
  const roots = Array.isArray(root) ? root : [root];
  for (const r of roots) {
    if (!r || typeof r === 'string') continue;
    const node = r as Json;
    if (pred(node)) return node;
    const found = findNode(childNodes(node), pred);
    if (found) return found;
  }
  return null;
}

beforeEach(() => {
  getPermission.mockReset();
  requestPermission.mockReset();
  servicesEnabled.mockReset();
  getPermission.mockResolvedValue(response(true));
  servicesEnabled.mockResolvedValue(true);
  announce = jest.spyOn(AccessibilityInfo, 'announceForAccessibility').mockImplementation(() => {});
  announce.mockClear();
});

afterEach(() => jest.restoreAllMocks());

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

  it('harita etiketi accessible öğede, haritadan önce gelir ve MapView accessible değildir', async () => {
    await render(<HomeScreen />);

    const label = screen.getByTestId('map-label');
    expect(label.props.accessible).toBe(true);
    expect(label.props.accessibilityLabel).toBe(tr.home.mapLabel);
    const map = screen.getByTestId('mock-map-view');
    expect(map.props.accessible).toBeUndefined();
    // Etiket, MapView ile aynı kapsayıcıda ve ondan önce render edilir (okuma sırası).
    const container = findNode(screen.toJSON(), (n) =>
      childNodes(n).some((c) => c.props.testID === 'mock-map-view'),
    );
    const kids = childNodes(container as Json);
    const mapIndex = kids.findIndex((k) => k.props.testID === 'mock-map-view');
    const labelIndex = kids.findIndex((k) => findNode(k, (n) => n.props.testID === 'map-label'));
    expect(labelIndex).toBeGreaterThanOrEqual(0);
    expect(labelIndex).toBeLessThan(mapIndex);
  });

  it('mesaj yokken canlı bölge sarmalayıcısı bağlı ve boştur (Android)', async () => {
    jest.replaceProperty(Platform, 'OS', 'android');
    await render(<HomeScreen />);
    await waitFor(() =>
      expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(true),
    );

    const live = findNode(screen.toJSON(), (n) => n.props.accessibilityLiveRegion === 'polite');
    expect(live).not.toBeNull();
    expect(childNodes(live as Json)).toHaveLength(0);
  });

  it('üst kaplamada ScrollView dokunuşları engellemez (box-none)', async () => {
    await render(<HomeScreen />);

    const scroll = findNode(screen.toJSON(), (n) => n.props.persistentScrollbar === true);
    expect(scroll).not.toBeNull();
    expect(scroll?.props.pointerEvents).toBe('box-none');
  });

  describe('üst dolgu (mapPadding)', () => {
    const layout = (height: number) => ({
      nativeEvent: { layout: { x: 0, y: 0, width: 400, height } },
    });
    const fireLayout = async (height: number) => {
      const overlay = screen.getByTestId('home-overlay');
      await act(async () => {
        (overlay.props.onLayout as (e: unknown) => void)(layout(height));
      });
    };
    const mapPadding = () => screen.getByTestId('mock-map-view').props.mapPadding;

    it('üst kaplamanın yüksekliğini haritanın üst dolgusu olarak geçirir', async () => {
      await render(<HomeScreen />);
      expect(mapPadding().top).toBe(0);

      await fireLayout(237);

      expect(mapPadding()).toEqual({ top: 237, right: 0, bottom: 0, left: 0 });
    });

    it('kaplama yüksekliği değişince (mesaj kartı açılıp kapanınca) dolgu güncellenir', async () => {
      getPermission.mockResolvedValue(response(false, 'denied', false));
      await render(<HomeScreen />);
      await screen.findByText(tr.map.location.denied);

      await fireLayout(300); // mesaj kartı açık
      expect(mapPadding().top).toBe(300);

      await fireLayout(237); // mesaj kartı kapalı
      expect(mapPadding().top).toBe(237);
    });

    it('aynı yükseklikle ikinci onLayout dolgu nesnesinin kimliğini değiştirmez', async () => {
      await render(<HomeScreen />);
      await fireLayout(237);
      const first = mapPadding();

      await fireLayout(237);

      expect(mapPadding()).toBe(first);
    });
  });

  it('gövde metinleri en az 2.0 yazı ölçeğine izin verir; başlık 1.3 kalır', async () => {
    getPermission.mockResolvedValue(response(false, 'denied', false));
    await render(<HomeScreen />);

    expect(screen.getByText(tr.home.title).props.maxFontSizeMultiplier).toBe(1.3);
    expect(screen.getByText(tr.home.subtitle).props.maxFontSizeMultiplier).toBeGreaterThanOrEqual(
      2,
    );
    expect(
      (await screen.findByText(tr.map.location.denied)).props.maxFontSizeMultiplier,
    ).toBeGreaterThanOrEqual(2);
    expect(screen.getByText(tr.map.attribution).props.maxFontSizeMultiplier).toBeGreaterThanOrEqual(
      2,
    );
  });

  describe('konum durumu (iOS)', () => {
    beforeEach(() => jest.replaceProperty(Platform, 'OS', 'ios'));

    it('izin reddedilince metin görünür, tek kanaldan (announce) duyurulur, canlı bölge kullanılmaz', async () => {
      getPermission.mockResolvedValue(response(false, 'denied', false));
      await render(<HomeScreen />);

      const text = await screen.findByText(tr.map.location.denied);
      expect(announce).toHaveBeenCalledTimes(1);
      expect(announce).toHaveBeenCalledWith(tr.map.location.denied);
      expect(screen.queryByRole('alert', { name: tr.map.location.denied })).toBeNull();
      let node: typeof text.parent = text;
      while (node) {
        expect(node.props.accessibilityLiveRegion).toBeUndefined();
        node = node.parent;
      }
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

  describe('konum durumu (Android)', () => {
    beforeEach(() => jest.replaceProperty(Platform, 'OS', 'android'));

    it('mesaj yalnızca accessibilityLiveRegion=polite içinde görünür; announce ve role=alert yok', async () => {
      getPermission.mockResolvedValue(response(false, 'denied', false));
      await render(<HomeScreen />);

      const text = await screen.findByText(tr.map.location.denied);
      expect(announce).not.toHaveBeenCalled();
      expect(screen.queryByRole('alert', { name: tr.map.location.denied })).toBeNull();
      let node: typeof text.parent = text;
      let inLive = false;
      while (node) {
        if (node.props.accessibilityLiveRegion === 'polite') inLive = true;
        node = node.parent;
      }
      expect(inLive).toBe(true);
      expect(screen.getByTestId('mock-map-view').props.showsUserLocation).toBe(false);
    });
  });

  it('konum durumu kartı başlık kartından önce gelir', async () => {
    getPermission.mockResolvedValue(response(false, 'denied', false));
    await render(<HomeScreen />);

    await screen.findByText(tr.map.location.denied);
    const texts = screen.getAllByText(/./).map((n) => n.props.children);
    expect(texts.indexOf(tr.map.location.denied)).toBeLessThan(texts.indexOf(tr.home.title));
  });
});
