/**
 * Time is injected everywhere below the view layer — no direct `new Date()` calls inside
 * domain/engine logic — so tests can produce reproducible results and nothing implicitly
 * depends on wall-clock time.
 */
export interface TTClock {
  now(): Date
}

export class SystemClock implements TTClock {
  now(): Date {
    return new Date()
  }
}

export class FixedClock implements TTClock {
  private readonly fixed: Date

  constructor(fixed: Date) {
    this.fixed = fixed
  }

  now(): Date {
    return this.fixed
  }

  static fromISO(iso: string): FixedClock | undefined {
    const date = new Date(iso)
    if (Number.isNaN(date.getTime())) return undefined
    return new FixedClock(date)
  }
}
