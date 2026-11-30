// Bygget av redigeringsgränssnittet. Det hamnar i R-paketet (publicering/inst/redigera) och checkas in,
// så att redigera() fungerar utan Node. Filnamnen är fasta (utan hash), och bygget är deterministiskt:
// CI bygger om och jämför med det incheckade (se .github/workflows/test.yml).
import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';
import { resolve } from 'node:path';

export default defineConfig({
  root: import.meta.dirname,
  base: './',
  plugins: [svelte()],
  build: {
    outDir: resolve(import.meta.dirname, '../publicering/inst/redigera'),
    emptyOutDir: true,
    sourcemap: false,
    chunkSizeWarningLimit: 1500,
    rollupOptions: {
      input: { redigera: resolve(import.meta.dirname, 'redigera.html') },
      output: {
        entryFileNames: 'assets/[name].js',
        chunkFileNames: 'assets/[name].js',
        // Typsnitt, bilder och stilmall får också fasta namn, direkt under assets/.
        assetFileNames: 'assets/[name][extname]',
      },
    },
  },
});
