import { act, renderHook, waitFor } from '@testing-library/react-native';
import * as Location from 'expo-location';
import React, { StrictMode, type ReactNode } from 'react';
import { AppState } from 'react-native';

import { useForegroundLocationStatus } from '@/location/useForegroundLocationStatus';

// Not: expo-location ve AppState taklittir; testler hook'un doğru çağrıları yaptığını ve
// durum eşlemesini sınar. Gerçek izin penceresi ve ayarlardan dönüş cihazda doğrulanmadı.

const getPermission = jest.mocked(Location.getForegroundPermissionsAsync);
const requestPermission = jest.mocked(Location.requestForegroundPermissionsAsync);
const servicesEnabled = jest.mocked(Location.hasServicesEnabledAsync);

function permission(status: string, granted: boolean, canAskAgain = true) {
  return { status, granted, canAskAgain } as Location.LocationPermissionResponse;
}

let appStateHandler: ((state: string) => void) | undefined;
const removeListener = jest.fn();

beforeEach(() => {
  jest.restoreAllMocks();
  jest.resetAllMocks();
  servicesEnabled.mockResolvedValue(true);
  appStateHandler = undefined;
  jest.spyOn(AppState, 'addEventListener').mockImplementation(((
    _type: string,
    handler: (state: string) => void,
  ) => {
    appStateHandler = handler;
    return { remove: removeListener };
  }) as never);
});

const strict = ({ children }: { children: ReactNode }) => <StrictMode>{children}</StrictMode>;

describe('useForegroundLocationStatus', () => {
  it('izin hiç sorulmamışsa StrictMode çift effect altında da tek istek yapar', async () => {
    getPermission.mockResolvedValue(permission('undetermined', false));
    requestPermission.mockResolvedValue(permission('granted', true));

    const { result } = await renderHook(() => useForegroundLocationStatus(), { wrapper: strict });

    await waitFor(() => expect(result.current).toBe('granted'));
    expect(requestPermission).toHaveBeenCalledTimes(1);
  });

  it.each([
    ['granted', true, true],
    ['denied', false, true],
    ['denied', false, false],
    ['undetermined', false, false],
  ])('durum %s (granted=%s, canAskAgain=%s) iken izin istemez', async (status, granted, can) => {
    getPermission.mockResolvedValue(permission(status, granted, can));

    const { result } = await renderHook(() => useForegroundLocationStatus());

    await waitFor(() => expect(result.current).not.toBe('pending'));
    expect(requestPermission).not.toHaveBeenCalled();
  });

  it('izin reddedilmişse denied döner', async () => {
    getPermission.mockResolvedValue(permission('denied', false, false));

    const { result } = await renderHook(() => useForegroundLocationStatus());

    await waitFor(() => expect(result.current).toBe('denied'));
  });

  it('konum servisi kapalıyken servicesDisabled, hata durumunda error döner (ayrı sonuçlar)', async () => {
    getPermission.mockResolvedValue(permission('granted', true));
    servicesEnabled.mockResolvedValue(false);
    const first = await renderHook(() => useForegroundLocationStatus());
    await waitFor(() => expect(first.result.current).toBe('servicesDisabled'));

    getPermission.mockRejectedValue(new Error('hata'));
    const second = await renderHook(() => useForegroundLocationStatus());
    await waitFor(() => expect(second.result.current).toBe('error'));
  });

  it('uygulama tekrar aktif olunca durumu yeniden kontrol eder', async () => {
    getPermission.mockResolvedValue(permission('denied', false, false));
    const { result } = await renderHook(() => useForegroundLocationStatus());
    await waitFor(() => expect(result.current).toBe('denied'));

    getPermission.mockResolvedValue(permission('granted', true));
    await act(async () => {
      appStateHandler?.('background');
    });
    expect(result.current).toBe('denied');
    await act(async () => {
      appStateHandler?.('active');
    });

    await waitFor(() => expect(result.current).toBe('granted'));
  });

  it('unmount sonrası bekleyen sonuç durumu değiştirmez ve dinleyici kaldırılır', async () => {
    // React unmount sonrası setState için uyarı vermez; bu yüzden useState ayarlayıcısı izlenir.
    const setterCalls: unknown[] = [];
    const realUseState = React.useState;
    jest.spyOn(React, 'useState').mockImplementation(((initial: unknown) => {
      const [value, setter] = realUseState(initial);
      const spied = (next: unknown) => {
        setterCalls.push(next);
        (setter as (v: unknown) => void)(next);
      };
      return [value, spied];
    }) as never);

    let resolve: (p: Location.LocationPermissionResponse) => void = () => {};
    getPermission.mockReturnValue(new Promise((r) => (resolve = r)));

    const { unmount } = await renderHook(() => useForegroundLocationStatus());
    await unmount();
    await act(async () => {
      resolve(permission('granted', true));
    });

    expect(setterCalls).not.toContain('granted');
    expect(removeListener).toHaveBeenCalledTimes(1);
  });

  it('kontrol: unmount edilmezse aynı izleme düzeneği setState çağrısını yakalar', async () => {
    const setterCalls: unknown[] = [];
    const realUseState = React.useState;
    jest.spyOn(React, 'useState').mockImplementation(((initial: unknown) => {
      const [value, setter] = realUseState(initial);
      const spied = (next: unknown) => {
        setterCalls.push(next);
        (setter as (v: unknown) => void)(next);
      };
      return [value, spied];
    }) as never);
    getPermission.mockResolvedValue(permission('granted', true));

    const { result } = await renderHook(() => useForegroundLocationStatus());
    await waitFor(() => expect(result.current).toBe('granted'));

    expect(setterCalls).toContain('granted');
  });

  it('izin isteği beklerken AppState active gelirse toplam istek sayısı 1 kalır', async () => {
    getPermission.mockResolvedValue(permission('undetermined', false));
    let resolveRequest: (p: Location.LocationPermissionResponse) => void = () => {};
    requestPermission.mockReturnValue(new Promise((r) => (resolveRequest = r)));

    const { result } = await renderHook(() => useForegroundLocationStatus());
    await waitFor(() => expect(requestPermission).toHaveBeenCalledTimes(1));

    await act(async () => {
      appStateHandler?.('active');
    });
    expect(requestPermission).toHaveBeenCalledTimes(1);
    expect(result.current).toBe('pending');

    await act(async () => {
      resolveRequest(permission('granted', true));
    });
    await waitFor(() => expect(result.current).toBe('granted'));
    expect(requestPermission).toHaveBeenCalledTimes(1);
  });
});
