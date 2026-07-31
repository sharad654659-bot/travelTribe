import { generateTTID, type RandomSource, type TTID } from '../foundation/ttid'
import { SplitMix64 } from './splitMix64'

class SplitMix64RandomSource implements RandomSource {
  private readonly rng: SplitMix64
  constructor(rng: SplitMix64) {
    this.rng = rng
  }
  nextBits(bits: number): bigint {
    const mask = (1n << BigInt(bits)) - 1n
    return this.rng.next() & mask
  }
}

/** Generates a reproducible ID from a seed — mirrors the Swift test fixtures' pattern of
 * seeding `SplitMix64` per entity so a given seed always produces the same identifier. */
export function deterministicId<Tag extends string>(
  seed: bigint,
  millisecondsSinceEpoch = 1_800_000_000_000n
): TTID<Tag> {
  const random = new SplitMix64RandomSource(new SplitMix64(seed))
  return generateTTID<Tag>(millisecondsSinceEpoch, random)
}
