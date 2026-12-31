import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import tailwindcss from '@tailwindcss/vite'
import vue from '@vitejs/plugin-vue'
import { defineConfig } from 'vite'

// File names stay the same between versions, so an update replaces them. The page asks for them with the
// version behind the name, so no cache on the way can answer with the files of an older one.
const version = readFileSync(new URL('../VERSION', import.meta.url), 'utf8').trim()

export default defineConfig({
  base: '/', // the page lives at /personal/quests too, so its files need full addresses
  plugins: [vue(), tailwindcss(), { name: 'version', enforce: 'post', transformIndexHtml: { order: 'post', handler: html => html.replace(/"(\/(?:app\.js|index\.css))"/g, `"$1?v=${version}"`) } }],
  define: { __APP_VERSION__: JSON.stringify(version) },
  resolve: { alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) } },
  build: {
    target: 'es2022', assetsInlineLimit: 0, modulePreload: false,
    rolldownOptions: { output: { entryFileNames: 'app.js', chunkFileNames: '[name].js', assetFileNames: '[name][extname]' } },
  },
})
