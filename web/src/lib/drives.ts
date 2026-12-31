// The lists of files on your drives, kept on the server. See drives.php.
import { api } from './api'

export interface Drive { id: string, name: string, kind: string, place: string, area: string, offsite: boolean, host: string, mount: string, rel: string, listing: number, files: number, bytes: number, total: number, free: number, seen_at: number, listed_at: number, here: boolean, health: Health | null }
export interface Health { state: 'good' | 'warn' | 'bad', temp: number | null, hours: number | null, sectors: number | null, wear: number | null, disk: string, at: number }
export interface Mark { drive: string, path: string, level: 'keep' | 'skip' }
export interface State { drives: Drive[], marks: Mark[], auto: string[], removed: { id: string, name: string }[] }
export interface Folder { drive?: string, path: string, files: number, bytes: number }
export interface Found { drive?: string, path?: string, name: string, size: number, at: number, copies: number, ghost?: number }
export interface Check { drive: string, path: string, files: number, bytes: number, copies: number, kinds: number, away: number, good: number, missing: { path: string, name: string, copies: number }[], on: Record<string, number> }
export interface Risk { drive: string, path: string, files: number, bytes: number, photo: number, video: number, document: number }

export const DRIVE_KINDS: Record<string, string> = { internal: 'Inside a computer', external: 'External disk', flash: 'Flash drive', nas: 'Network storage', cloud: 'Cloud', other: 'Something else' }
export const HEALTH = { good: 'Healthy', warn: 'Keep an eye on it', bad: 'Failing' }
const time = (h: number) => h < 48 ? `${h} hours` : h < 17520 ? `${Math.round(h / 24).toLocaleString('en')} days` : `${(h / 8766).toFixed(1)} years`
/** The numbers behind it, in words. */
export const healthText = (h: Health) => [h.disk, h.temp != null && `${h.temp} °C`, h.hours && `switched on for ${time(h.hours)}`, h.sectors ? `${h.sectors.toLocaleString('en')} damaged ${h.sectors === 1 ? 'spot' : 'spots'}` : h.sectors === 0 && 'no damaged spots', h.wear != null && `${h.wear}% worn`].filter(Boolean).join(', ')
export const drives = (op = 'drives', more: Record<string, any> = {}): Promise<State> => api({ op, ...more })
/** Where a file is on the computer its drive was last in, written the way that computer writes it. */
export const placeOf = (d: Drive, path: string, name = '') => {
  if (d.kind === 'cloud' && !d.host) return '/' + [path, name].filter(Boolean).join('/')
  const windows = /^[A-Z]:|^\\\\/i.test(d.mount), parts = [d.rel, path, name].filter(Boolean).join('/')
  return windows ? d.mount.replace(/\\?$/, '\\') + parts.replace(/\//g, '\\') : d.mount.replace(/\/$/, '') + '/' + parts
}
/** The mark that counts for a folder: its own, or the nearest one above it. */
export const markOf = (marks: Mark[], drive: string, path: string) => marks.filter(m => m.drive === drive && (m.path === '' || m.path === path || path.startsWith(m.path + '/'))).sort((a, b) => b.path.length - a.path.length)[0]
