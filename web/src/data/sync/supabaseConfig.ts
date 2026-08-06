/**
 * The Supabase project's URL and publishable (anon) key — the same project the native
 * app talks to (see `SupabaseConfig.swift`). Both are safe to ship client-side by
 * design: Row Level Security, not key secrecy, is the actual access boundary (verified
 * directly against the live project — see the migration history for the exact queries).
 * No service_role key is ever referenced here or anywhere else in the app.
 */
export const SUPABASE_URL = 'https://fmvvmakuphlrzukalmua.supabase.co'
export const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_dPwu75zgWOVK3CzdeWpamg_-Gyil4Ha'
