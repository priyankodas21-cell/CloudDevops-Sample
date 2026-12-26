import js from '@eslint/js';
import globals from 'globals';

export default [
  { ignores: ['dist/', 'coverage/', 'infra/'] },
  js.configs.recommended,
  { languageOptions: { globals: globals.node } },
];
