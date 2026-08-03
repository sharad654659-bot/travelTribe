import type { NextConfig } from 'next'

/**
 * Fully static export — the app is local-first (IndexedDB via Dexie, no backend), so
 * there's nothing for Next's server runtime to do. Every screen that touches a runtime
 * id (trip, suggestion) reads it from a query string rather than a dynamic path segment
 * (`/trip?id=…`, not `/trips/[tripId]`) — `output: 'export'` cannot serve arbitrary
 * runtime-only ids as path segments (verified: a dynamic route with no
 * `generateStaticParams()` fails the build, and even one placeholder param risks a
 * client/server hydration mismatch the moment a real id loads). Query strings sidestep
 * that entirely: every route resolves to exactly one static HTML file, and the id is
 * read client-side via `useSearchParams()`.
 */
const nextConfig: NextConfig = {
  output: 'export',
}

export default nextConfig
