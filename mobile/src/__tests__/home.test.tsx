import { render, screen } from '@testing-library/react-native';

import HomeScreen from '@/app/index';
import tr from '@/i18n/locales/tr.json';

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
});
