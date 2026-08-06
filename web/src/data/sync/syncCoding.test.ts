import { describe, expect, it } from 'vitest'
import { stringifyForSync } from './syncCoding'

describe('stringifyForSync', () => {
  it('encodes a bigint as a plain JSON number instead of throwing', () => {
    const json = stringifyForSync({ lamport: 42n })
    expect(json).toBe('{"lamport":42}')
    expect(JSON.parse(json)).toEqual({ lamport: 42 })
  })

  it('round-trips a bigint through a plain number for realistic magnitudes', () => {
    const original = 9_007_199_254_740n // well within Number.MAX_SAFE_INTEGER
    const json = stringifyForSync({ lamport: original })
    const parsed = JSON.parse(json) as { lamport: number }
    expect(BigInt(parsed.lamport)).toBe(original)
  })

  it('encodes a nested bigint (e.g. inside a money amount) too, not just top-level', () => {
    const json = stringifyForSync({ cost: { minorUnits: 500n, currency: 'EUR' } })
    expect(JSON.parse(json)).toEqual({ cost: { minorUnits: 500, currency: 'EUR' } })
  })

  it('encodes a Date as ISO-8601 with millisecond precision', () => {
    const date = new Date('2027-06-12T09:30:00.500Z')
    const json = stringifyForSync({ sentAt: date })
    expect(JSON.parse(json)).toEqual({ sentAt: '2027-06-12T09:30:00.500Z' })
  })

  it('round-trips a Date losslessly via new Date(...) on the parsed string', () => {
    const original = new Date('2027-06-12T09:30:00.500Z')
    const json = stringifyForSync({ sentAt: original })
    const parsed = JSON.parse(json) as { sentAt: string }
    expect(new Date(parsed.sentAt).getTime()).toBe(original.getTime())
  })
})
