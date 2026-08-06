import { useState } from 'react'
import { signIn, signUp } from '../../data/sync/supabaseAuth'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import styles from './LoginScreen.module.css'

type Mode = 'login' | 'register'

/** The app's entry gate — real Supabase Auth (email/password), mirroring native's
 * `LoginView`. Sign-up collects a display name too (Supabase Auth itself only knows
 * email/password); `onRegisterName` hands it to `RootGate`, which attaches it to the
 * `Traveler` record created once the session lands, falling back to the email's local
 * part if the user never gets here (e.g. a returning device). */
export function LoginScreen({ onRegisterName }: { onRegisterName: (name: string) => void }) {
  const [mode, setMode] = useState<Mode>('login')

  const [loginEmail, setLoginEmail] = useState('')
  const [loginPassword, setLoginPassword] = useState('')

  const [name, setName] = useState('')
  const [registerEmail, setRegisterEmail] = useState('')
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')

  const [error, setError] = useState<string | undefined>(undefined)
  const [info, setInfo] = useState<string | undefined>(undefined)
  const [submitting, setSubmitting] = useState(false)

  function switchMode(next: Mode) {
    setMode(next)
    setError(undefined)
    setInfo(undefined)
  }

  async function handleLogin() {
    if (loginEmail.trim().length === 0 || loginPassword.length === 0) {
      setError('Enter your email and password.')
      return
    }
    setSubmitting(true)
    setError(undefined)
    try {
      await signIn(loginEmail.trim(), loginPassword)
      // Auth state change fires RootGate's session listener — nothing else to do here.
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not log in.')
    } finally {
      setSubmitting(false)
    }
  }

  async function handleRegister() {
    if (name.trim().length === 0) {
      setError('Enter your name.')
      return
    }
    if (password !== confirmPassword) {
      setError('Passwords don’t match.')
      return
    }
    setSubmitting(true)
    setError(undefined)
    try {
      onRegisterName(name.trim())
      const session = await signUp(registerEmail.trim(), password)
      if (session === undefined) {
        setInfo('Check your inbox to confirm your email, then log in.')
        setMode('login')
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not create your account.')
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <div className={styles.container}>
      <div className={styles.hero}>
        <div className={styles.heroEmoji}>🧳</div>
        <div className={styles.wordmark}>Travel Tribe</div>
        <div className={styles.tagline}>Plan trips together, split costs fairly.</div>
      </div>

      <div className={styles.card}>
        <div className={styles.tabs}>
          <button
            type="button"
            className={mode === 'login' ? `${styles.tab} ${styles.tabActive}` : styles.tab}
            onClick={() => switchMode('login')}
          >
            Log in
          </button>
          <button
            type="button"
            className={mode === 'register' ? `${styles.tab} ${styles.tabActive}` : styles.tab}
            onClick={() => switchMode('register')}
          >
            Register
          </button>
        </div>

        {mode === 'login' ? (
          <>
            <div className={styles.field}>
              <label htmlFor="login-email">Email</label>
              <input
                id="login-email"
                type="email"
                placeholder="you@example.com"
                value={loginEmail}
                onChange={(e) => { setLoginEmail(e.target.value); setError(undefined) }}
                autoFocus
              />
            </div>
            <div className={styles.field}>
              <label htmlFor="login-password">Password</label>
              <input
                id="login-password"
                type="password"
                placeholder="••••••••"
                value={loginPassword}
                onChange={(e) => { setLoginPassword(e.target.value); setError(undefined) }}
                onKeyDown={(e) => { if (e.key === 'Enter') void handleLogin() }}
              />
            </div>

            {info !== undefined && <div className={styles.disclaimer}>{info}</div>}
            {error !== undefined && <div className={styles.error}>{error}</div>}

            <PrimaryButton onClick={() => void handleLogin()} disabled={submitting}>Log in</PrimaryButton>
            <button type="button" className={styles.linkButton} onClick={() => switchMode('register')}>
              New here? Create an account
            </button>
          </>
        ) : (
          <>
            <div className={styles.field}>
              <label htmlFor="register-name">Your name</label>
              <input
                id="register-name"
                placeholder="e.g. Alex"
                value={name}
                onChange={(e) => { setName(e.target.value); setError(undefined) }}
                autoFocus
              />
            </div>
            <div className={styles.field}>
              <label htmlFor="register-email">Email</label>
              <input
                id="register-email"
                type="email"
                placeholder="you@example.com"
                value={registerEmail}
                onChange={(e) => { setRegisterEmail(e.target.value); setError(undefined) }}
              />
            </div>
            <div className={styles.row2}>
              <div className={styles.field}>
                <label htmlFor="register-password">Password</label>
                <input
                  id="register-password"
                  type="password"
                  placeholder="At least 6 characters"
                  value={password}
                  onChange={(e) => { setPassword(e.target.value); setError(undefined) }}
                />
              </div>
              <div className={styles.field}>
                <label htmlFor="register-confirm">Confirm</label>
                <input
                  id="register-confirm"
                  type="password"
                  placeholder="Repeat password"
                  value={confirmPassword}
                  onChange={(e) => { setConfirmPassword(e.target.value); setError(undefined) }}
                  onKeyDown={(e) => { if (e.key === 'Enter') void handleRegister() }}
                />
              </div>
            </div>

            {error !== undefined && <div className={styles.error}>{error}</div>}

            <PrimaryButton onClick={() => void handleRegister()} disabled={submitting}>Create account</PrimaryButton>
            <button type="button" className={styles.linkButton} onClick={() => switchMode('login')}>
              Already have an account? Log in
            </button>
          </>
        )}

        <div className={styles.disclaimer}>
          Your account syncs across web and the iOS app — real email, real password.
        </div>
      </div>
    </div>
  )
}
