// Files in your Nextcloud, through files.php and api.php.
import { api } from './api'

export interface Entry { name: string, folder: boolean, size: number, at: number }
export interface Cloud { base: string, user: string, backup: boolean, backed: number, trouble: string }
const PIECE = 8 * 1024 * 1024

export const join = (dir: string, name: string) => `${dir}/${name}`
export const sizeText = (n: number) => n < 1000 ? `${n} B` : n < 1e6 ? `${(n / 1e3).toFixed(0)} KB` : n < 1e9 ? `${(n / 1e6).toFixed(1)} MB` : `${(n / 1e9).toFixed(2)} GB`
export const downloadUrl = (path: string) => 'files.php?path=' + encodeURIComponent(path)
export const list = async (path: string): Promise<Entry[]> => (await api({ op: 'nc_list', path })).sort((a: Entry, b: Entry) => +b.folder - +a.folder || a.name.localeCompare(b.name, undefined, { numeric: true }))

const put = async (query: Record<string, string>, body: Blob | null, stop: AbortSignal) => {
  for (let go = 1; ; go++) {
    try {
      const r = await fetch('files.php?' + new URLSearchParams(query), { method: 'PUT', headers: { 'X-Quest': '1', 'Content-Type': 'application/octet-stream' }, body, signal: stop })
      const j = await r.json().catch(() => ({}))
      if (r.ok) return
      throw Object.assign(new Error(j.error || `The server answered ${r.status}`), { final: r.status < 500 })
    }
    catch (x: any) {
      // A dropped connection is worth another try. A clear no is not.
      if (stop.aborted || x.final || go === 3 || query.part === '0') throw x
      await new Promise(r => setTimeout(r, go * 1500))
    }
  }
}
/** Sends one file. Large ones go in pieces, so Cloudflare's limit per request does not matter. */
export const upload = async (file: File, path: string, replace: boolean, stop: AbortSignal, progress: (sent: number) => void) => {
  const more: Record<string, string> = replace ? { replace: '1' } : {}
  if (file.size <= PIECE) { await put({ path, ...more }, file, stop); return progress(file.size) }
  const id = [...crypto.getRandomValues(new Uint8Array(12))].map(b => b.toString(16).padStart(2, '0')).join(''), base = { path, upload: id, size: String(file.size), ...more }
  for (let at = 0, part = 1; at < file.size; at += PIECE, part++) { await put({ ...base, part: String(part) }, file.slice(at, at + PIECE), stop); progress(Math.min(file.size, at + PIECE)) }
  await put({ ...base, part: '0' }, null, stop)
}
