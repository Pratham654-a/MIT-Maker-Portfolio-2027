import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';

// TokenFlux is a fully static, client-side application.
// base: './' keeps asset URLs relative so the dist/ folder can be hosted
// on any static host (GitHub Pages project sites, Netlify, Cloudflare Pages,
// S3, nginx) without a server runtime.
export default defineConfig({
  base: './',
  plugins: [react(), tailwindcss()],
  build: {
    target: 'es2022',
    sourcemap: false,
    chunkSizeWarningLimit: 1800,
    rollupOptions: {
      output: {
        manualChunks(id) {
          if (id.includes('node_modules')) {
            if (id.includes('recharts') || id.includes('d3-') || id.includes('victory')) return 'charts';
            // js-tiktoken is intentionally NOT forced into one manual chunk: returning
            // undefined lets Rollup keep its dynamic imports as lazy per-encoding chunks
            // so only the selected rank table is loaded when token counting starts.
            if (id.includes('js-tiktoken')) return undefined;
            if (id.includes('react')) return 'react';
            return 'vendor';
          }
          if (id.includes('src/engine')) return 'engine';
          return undefined;
        },
      },
    },
  },
  worker: {
    format: 'es',
  },
});
