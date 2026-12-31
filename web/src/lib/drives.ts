// The lists of files on your drives, kept on the server. See drives.php.
import { api } from './api'

export interface Drive { id: string, name: string, kind: string, place: string, offsite: boolean, host: string, mount: string, rel: string, listing: number, files: number, bytes: number, total: number, free: number, seen_at: number, listed_at: number, here: boolean }
export interface Mark { drive: string, path: string, level: 'keep' | 'skip' }
export interface State { drives: Drive[], marks: Mark[] }
export interface Folder { drive?: string, path: string, files: number, bytes: number }
export interface Found { drive?: string, path?: string, name: string, size: number, at: number, copies: number }
export interface Check { drive: string, path: string, files: number, bytes: number, copies: number, kinds: number, away: number, good: number, missing: { path: string, name: string, copies: number }[], on: Record<string, number> }
export interface Risk { drive: string, path: string, files: number, bytes: number, photo: number, video: number, document: number }

export const DRIVE_KINDS: Record<string, string> = { internal: 'Inside a computer', external: 'External disk', flash: 'Flash drive', nas: 'Network storage', cloud: 'Cloud', other: 'Something else' }
export const drives = (op = 'drives', more: Record<string, any> = {}): Promise<State> => api({ op, ...more })
/** Where a file is on the computer its drive was last in, written the way that computer writes it. */
export const placeOf = (d: Drive, path: string, name = '') => {
  if (d.kind === 'cloud' && !d.host) return '/' + [path, name].filter(Boolean).join('/')
  const windows = /^[A-Z]:|^\\\\/i.test(d.mount), parts = [d.rel, path, name].filter(Boolean).join('/')
  return windows ? d.mount.replace(/\\?$/, '\\') + parts.replace(/\//g, '\\') : d.mount.replace(/\/$/, '') + '/' + parts
}
/** The mark that counts for a folder: its own, or the nearest one above it. */
export const markOf = (marks: Mark[], drive: string, path: string) => marks.filter(m => m.drive === drive && (m.path === '' || m.path === path || path.startsWith(m.path + '/'))).sort((a, b) => b.path.length - a.path.length)[0]
