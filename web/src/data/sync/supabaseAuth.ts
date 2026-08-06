import type { Session } from '@supabase/supabase-js'
import { supabase } from './supabaseClient'

/** Thin wrapper around `supabase.auth` — the one place the app talks to Supabase Auth
 * directly, mirroring native's `SupabaseAuthService`. */

export async function signIn(email: string, password: string): Promise<Session> {
  const { data, error } = await supabase.auth.signInWithPassword({ email, password })
  if (error !== null) throw error
  if (data.session === null) throw new Error('Sign in did not return a session.')
  return data.session
}

/** Returns `undefined` when Supabase requires email confirmation before a session is
 * issued (the project default) — the caller should tell the user to check their inbox
 * and switch to the login tab, rather than treating this as an error. */
export async function signUp(email: string, password: string): Promise<Session | undefined> {
  const { data, error } = await supabase.auth.signUp({ email, password })
  if (error !== null) throw error
  return data.session ?? undefined
}

export async function signOut(): Promise<void> {
  const { error } = await supabase.auth.signOut()
  if (error !== null) throw error
}

/** Subscribes to auth state changes — fires once immediately with the current session
 * (restored from localStorage, or `null`), then again on every sign-in/sign-out. Returns
 * an unsubscribe function. */
export function onAuthStateChange(callback: (session: Session | null) => void): () => void {
  const { data } = supabase.auth.onAuthStateChange((_event, session) => callback(session))
  return () => data.subscription.unsubscribe()
}
