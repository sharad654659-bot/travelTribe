import { touch } from '../core/domain/recordMetadata'
import type { Membership } from '../core/domain/trip'
import { CURRENT_USER_ID } from '../data/sampleDataSeeder'
import { tripRepository } from './useTripListModel'
import { membershipRepository } from './useTribeModel'

/** The locally-chosen display identity for the "login" gate. There is no accounts
 * backend at this milestone (see currentTravelerContext.tsx) — this is a one-time local
 * preference, not authentication, kept in localStorage rather than IndexedDB since it's
 * a device setting, not app data. */
export interface LocalProfile {
  name: string
  emoji: string
  email?: string
}

/** A registered local account. Email/password are a convenience gate on this one
 * device, not real authentication — there is no server to check them against, so the
 * password is hashed only to avoid keeping it in plain text, not to make this secure. */
interface LocalAccount {
  name: string
  email: string
  emoji: string
  passwordHash: string
}

const PROFILE_KEY = 'tt.profile'
const ACCOUNTS_KEY = 'tt.accounts'

async function hashPassword(password: string): Promise<string> {
  const data = new TextEncoder().encode(password)
  const digest = await crypto.subtle.digest('SHA-256', data)
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

function normalizeEmail(email: string): string {
  return email.trim().toLowerCase()
}

export function loadProfile(): LocalProfile | undefined {
  try {
    const raw = localStorage.getItem(PROFILE_KEY)
    if (raw === null) return undefined
    const parsed: unknown = JSON.parse(raw)
    if (
      typeof parsed !== 'object' || parsed === null ||
      typeof (parsed as LocalProfile).name !== 'string' ||
      typeof (parsed as LocalProfile).emoji !== 'string'
    ) {
      return undefined
    }
    return parsed as LocalProfile
  } catch {
    return undefined
  }
}

function saveProfile(profile: LocalProfile): void {
  localStorage.setItem(PROFILE_KEY, JSON.stringify(profile))
}

export function clearProfile(): void {
  localStorage.removeItem(PROFILE_KEY)
}

function listAccounts(): LocalAccount[] {
  try {
    const raw = localStorage.getItem(ACCOUNTS_KEY)
    if (raw === null) return []
    const parsed: unknown = JSON.parse(raw)
    return Array.isArray(parsed) ? (parsed as LocalAccount[]) : []
  } catch {
    return []
  }
}

function saveAccounts(accounts: LocalAccount[]): void {
  localStorage.setItem(ACCOUNTS_KEY, JSON.stringify(accounts))
}

export interface RegisterInput {
  name: string
  email: string
  password: string
  emoji: string
}

/** Creates a new local account and signs into it. Fails if the email is already
 * registered on this device or the password is too short. */
export async function registerAccount(input: RegisterInput): Promise<{ ok: true } | { ok: false; error: string }> {
  const name = input.name.trim()
  const email = normalizeEmail(input.email)
  if (name.length === 0) return { ok: false, error: 'Enter your name.' }
  if (!email.includes('@')) return { ok: false, error: 'Enter a valid email address.' }
  if (input.password.length < 6) return { ok: false, error: 'Password must be at least 6 characters.' }

  const accounts = listAccounts()
  if (accounts.some((a) => a.email === email)) {
    return { ok: false, error: 'An account with this email already exists — try logging in instead.' }
  }

  const passwordHash = await hashPassword(input.password)
  accounts.push({ name, email, emoji: input.emoji, passwordHash })
  saveAccounts(accounts)
  saveProfile({ name, emoji: input.emoji, email })
  return { ok: true }
}

export interface LoginInput {
  email: string
  password: string
}

/** Signs into an existing local account by email + password, checked against what was
 * hashed at registration time on this same device. */
export async function loginWithEmail(input: LoginInput): Promise<{ ok: true } | { ok: false; error: string }> {
  const email = normalizeEmail(input.email)
  const account = listAccounts().find((a) => a.email === email)
  if (account === undefined) return { ok: false, error: 'No account found with that email on this device.' }

  const passwordHash = await hashPassword(input.password)
  if (passwordHash !== account.passwordHash) return { ok: false, error: 'Incorrect password.' }

  saveProfile({ name: account.name, emoji: account.emoji, email: account.email })
  return { ok: true }
}

/** Carries the chosen name/emoji onto the current user's existing membership row in
 * every trip, so avatars reflect the login choice immediately (rather than only on the
 * next trip created). A no-op for trips with no membership row for "you" yet. */
export async function applyProfileToAllTrips(profile: LocalProfile): Promise<void> {
  const trips = await tripRepository.trips({ includeArchived: true })
  const now = new Date()
  for (const trip of trips) {
    const existing = await membershipRepository.membership(trip.id, CURRENT_USER_ID)
    if (existing === undefined) continue
    const updated: Membership = {
      ...existing,
      profile: { ...existing.profile, nickname: profile.name, favoriteEmoji: profile.emoji },
      metadata: touch(existing.metadata, CURRENT_USER_ID, now),
    }
    await membershipRepository.upsert(updated)
  }
}
