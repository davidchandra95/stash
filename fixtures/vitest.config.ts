import { fileURLToPath } from 'node:url'

// Regenerates the shared JSON fixtures. Kept out of `npm test`: the *.fixtures.ts
// suffix is not picked up by the app's own Vitest configuration.
export default {
  root: fileURLToPath(new URL('..', import.meta.url)),
  test: { include: ['fixtures/**/*.fixtures.ts'], environment: 'jsdom', testTimeout: 600_000 },
}
