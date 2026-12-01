// Bygget av redigeringsgränssnittet. Det hamnar i R-paketet (publicering/inst/redigera) och checkas in,
// så att redigera() fungerar utan Node. Filnamnen är fasta (utan hash), och bygget är deterministiskt:
// CI bygger om och jämför med det incheckade (se .github/workflows/test.yml).
//
// Silhuetterna (src/assets/arter/silhuetter.json) byggs inte in: verktyget läser dem ur repot med
// GET /api/silhuetter. Annars blev det incheckade bygget inaktuellt varje gång någon skickade en ny
// silhuett, och CI blev rött på main.
import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';
import { resolve } from 'node:path';

export default defineConfig({
  root: import.meta.dirname,
  base: './',
  plugins: [svelte()],
  resolve: {
    alias: [{ find: /^(\.\.\/)+assets\/arter\/silhuetter\.json$/, replacement: resolve(import.meta.dirname, 'src/redigera/inga-silhuetter.json') }],
  },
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
