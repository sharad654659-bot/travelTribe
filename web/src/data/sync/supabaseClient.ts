import { createClient } from '@supabase/supabase-js'
import { SUPABASE_PUBLISHABLE_KEY, SUPABASE_URL } from './supabaseConfig'

/** The single shared Supabase client — session persistence (localStorage) and auth
 * token refresh are handled internally by the SDK, mirroring how `supabase-swift`
 * auto-syncs the session's access token into request headers on native. */
export const supabase = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY)
