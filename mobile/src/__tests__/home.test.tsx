import { render, screen } from '@testing-library/react-native';

import HomeScreen from '@/app/index';

describe('HomeScreen', () => {
  it('başlığı başlık rolü ve erişilebilirlik etiketiyle gösterir', async () => {
    await render(<HomeScreen />);

    const header = screen.getByRole('header');
    expect(header).toBeTruthy();
    expect(header.props.accessibilityLabel).toBe('Sumru');
  });

  it('alt başlığı erişilebilirlik etiketiyle gösterir', async () => {
    await render(<HomeScreen />);

    expect(screen.getByLabelText('Erişilebilir kampüs ve şehir navigasyonu')).toBeTruthy();
  });
});
