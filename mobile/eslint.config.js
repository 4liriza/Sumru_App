const { defineConfig, globalIgnores } = require('eslint/config');
const expoConfig = require('eslint-config-expo/flat');
const prettierConfig = require('eslint-config-prettier/flat');

module.exports = defineConfig([
  expoConfig,
  prettierConfig,
  {
    // Harita kütüphanesine yalnızca sarmalayıcı klasörü dokunabilir (CLAUDE.md proje kararı).
    files: ['**/*.{js,jsx,ts,tsx}'],
    ignores: ['src/components/map/**'],
    rules: {
      'no-restricted-imports': [
        'error',
        {
          patterns: [
            {
              group: ['react-native-maps', 'react-native-maps/*'],
              message:
                'react-native-maps yalnızca src/components/map/ altından import edilir; SumruMap kullanın.',
            },
          ],
        },
      ],
    },
  },
  globalIgnores(['dist/*', 'node_modules/*', '.expo/*', 'coverage/*']),
]);
