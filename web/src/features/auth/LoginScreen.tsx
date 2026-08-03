import { useState } from 'react'
import { loadProfile, loginWithEmail, registerAccount, type LocalProfile } from '../../viewmodels/profile'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import styles from './LoginScreen.module.css'

const EMOJI_OPTIONS = ['🧭', '🗺️', '🎒', '😎', '🏖️', '📸', '🌍', '✈️']

type Mode = 'login' | 'register'

/** The app's entry gate. There's no accounts backend at this milestone (see
 * currentTravelerContext.tsx) — email/password are checked against accounts registered
 * earlier on this same device (localStorage), not a real server, so this personalizes
 * the device rather than authenticating anything remotely. */
export function LoginScreen({ onLogin }: { onLogin: (profile: LocalProfile) => void }) {
  const [mode, setMode] = useState<Mode>('login')

  const [loginEmail, setLoginEmail] = useState('')
  const [loginPassword, setLoginPassword] = useState('')

  const [name, setName] = useState('')
  const [registerEmail, setRegisterEmail] = useState('')
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [emoji, setEmoji] = useState(EMOJI_OPTIONS[0])

  const [error, setError] = useState<string | undefined>(undefined)
  const [submitting, setSubmitting] = useState(false)

  function switchMode(next: Mode) {
    setMode(next)
    setError(undefined)
  }

  async function handleLogin() {
    if (loginEmail.trim().length === 0 || loginPassword.length === 0) {
      setError('Enter your email and password.')
      return
    }
    setSubmitting(true)
    const result = await loginWithEmail({ email: loginEmail, password: loginPassword })
    setSubmitting(false)
    if (!result.ok) {
      setError(result.error)
      return
    }
    onLogin(loadProfile()!)
  }

  async function handleRegister() {
    if (password !== confirmPassword) {
      setError('Passwords don’t match.')
      return
    }
    setSubmitting(true)
    const result = await registerAccount({ name, email: registerEmail, password, emoji })
    setSubmitting(false)
    if (!result.ok) {
      setError(result.error)
      return
    }
    onLogin(loadProfile()!)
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

            <div className={styles.field}>
              <label>Pick an avatar</label>
              <div className={styles.emojiGrid}>
                {EMOJI_OPTIONS.map((option) => (
                  <button
                    key={option}
                    type="button"
                    className={option === emoji ? `${styles.emojiOption} ${styles.emojiOptionSelected}` : styles.emojiOption}
                    aria-pressed={option === emoji}
                    aria-label={`Avatar ${option}`}
                    onClick={() => setEmoji(option)}
                  >
                    {option}
                  </button>
                ))}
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
          Stored on this device only — this isn't a real account system, and there's no password recovery.
        </div>
      </div>
    </div>
  )
}
