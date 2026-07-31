import { generateTTIDNow, ttidToString, type TTID } from '../../core/foundation/ttid'
import type { MediaRef } from '../../core/domain/identifiers'
import { db, type TravelTribeDB } from '../db'

/**
 * Local photo storage for suggestions, replacing the native `LocalMediaStore` (which
 * wrote JPEGs to the app's Application Support directory). IndexedDB stores the Blob
 * directly; the browser resolves it to a displayable URL via `URL.createObjectURL`.
 */
export class MediaRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async save(blob: Blob): Promise<MediaRef> {
    const id = generateTTIDNow<'Media'>()
    await this.database.media.put({ id: ttidToString(id), contentType: blob.type, blob })
    return { id, contentType: blob.type }
  }

  /** Returns a fresh object URL for the media, or undefined if it isn't stored locally.
   * Callers should `URL.revokeObjectURL` it when no longer displayed. */
  async objectURL(id: TTID<'Media'>): Promise<string | undefined> {
    const row = await this.database.media.get(ttidToString(id))
    return row !== undefined ? URL.createObjectURL(row.blob) : undefined
  }

  async delete(id: TTID<'Media'>): Promise<void> {
    await this.database.media.delete(ttidToString(id))
  }
}
