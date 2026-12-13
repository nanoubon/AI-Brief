import { svelte } from '@sveltejs/vite-plugin-svelte'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [svelte()],
  // The default target makes the minifier rewrite light-dark() into a prefers-color-scheme hack that ignores :root color-scheme.
  build: { cssTarget: 'safari18' },
})
