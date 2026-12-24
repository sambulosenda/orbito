import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://bezelcut.com',
  output: 'static',
  trailingSlash: 'never',
  build: {
    format: 'file',
    // Not the default _astro: browsers may hold a "not found" for files there for a year (see worker.js).
    assets: 'assets',
  },
  vite: {
    server: {
      fs: {
        allow: ['..'],
      },
    },
  },
});
