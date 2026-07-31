/**
 * A seeded, portable PRNG so "randomized" tests are reproducible — mirrors the Swift test
 * suite's `SplitMix64`, so a failing seed is always re-runnable, in either language.
 */
export class SplitMix64 {
  private state: bigint
  private static readonly MASK64 = (1n << 64n) - 1n

  constructor(seed: bigint) {
    this.state = seed & SplitMix64.MASK64
  }

  next(): bigint {
    this.state = (this.state + 0x9e3779b97f4a7c15n) & SplitMix64.MASK64
    let z = this.state
    z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & SplitMix64.MASK64
    z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & SplitMix64.MASK64
    return (z ^ (z >> 31n)) & SplitMix64.MASK64
  }
}
