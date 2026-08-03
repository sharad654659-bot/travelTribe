import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'

// Vitest runs independently of Next's own build/dev toolchain — it needs its own Vite
// instance (a devDependency solely for this) to transform TSX for the test runner.
export default defineConfig({
  plugins: [react()],
  test: {
    environment: 'jsdom',
    setupFiles: ['./src/test-setup.ts'],
    globals: true,
  },
})
