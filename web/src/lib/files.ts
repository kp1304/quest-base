// Files in your Nextcloud, through files.php and api.php.
import { api } from './api'
import { area, SERVER } from './route'

export interface Entry {
  name: string
  folder: boolean
  size: number
  at: number
  thumb?: boolean
  path?: string
}
export interface Cloud {
  can_backup: boolean
  root: string
  other: boolean
  base: string
  user: string
  backup: boolean
  backed: number
  trouble: string
}
const PIECE = 8 * 1024 * 1024

export const join = (dir: string, name: string) => `${dir}/${name}`
export const sizeText = (n: number) =>
  n < 1000
    ? `${n} B`
    : n < 1e6
      ? `${(n / 1e3).toFixed(0)} KB`
      : n < 1e9
        ? `${(n / 1e6).toFixed(1)} MB`
        : `${(n / 1e9).toFixed(2)} GB`
export interface Place {
  id: number
  name: string
  url: string
  login: string
  own: number
  kind: string
}
export const downloadUrl = (path: string, folder = false, place = 0) =>
  `${SERVER}/files.php?side=${area.value}&path=${encodeURIComponent(path)}` +
  (folder ? '&folder=1' : '') +
  (place ? `&cloud=${place}` : '')
export const thumbUrl = (path: string, at: number) =>
  `${SERVER}/files.php?side=${area.value}&path=${encodeURIComponent(path)}&thumb=1&v=${at}`
/** What a file is, from the end of its name. Also used for the lists of your drives. */
export const TYPES: Record<string, string[]> = {
  photo: 'jpg jpeg png gif webp heic heif avif bmp tif tiff svg raw cr2 cr3 nef arw dng psd'.split(' '),
  video: 'mp4 mov mkv avi webm m4v wmv flv mpg mpeg 3gp mts'.split(' '),
  music: 'mp3 flac wav m4a aac ogg opus wma aiff mid'.split(' '),
  document: 'pdf doc docx odt rtf txt md xls xlsx ods csv ppt pptx odp pages numbers key epub'.split(' '),
  archive: 'zip rar 7z tar gz tgz bz2 xz zst iso img dmg'.split(' '),
}
export const typeOf = (name: string) => {
  const e = name.slice(name.lastIndexOf('.') + 1).toLowerCase()
  return Object.keys(TYPES).find(k => TYPES[k].includes(e)) || 'other'
}
export const list = async (path: string): Promise<Entry[]> => api({ op: 'nc_list', path })
export const byName = (a: { name: string }, b: { name: string }) =>
  a.name.localeCompare(b.name, undefined, { numeric: true })

const put = async (query: Record<string, string>, body: Blob | null, stop: AbortSignal) => {
  const side = query.side || area.value
  for (let go = 1; ; go++) {
    try {
      const r = await fetch(`${SERVER}/files.php?` + new URLSearchParams({ side, ...query }), {
        method: 'PUT',
        headers: { 'X-Quest': '1', 'Content-Type': 'application/octet-stream' },
        body,
        signal: stop,
      })
      const j = await r.json().catch(() => ({}))
      if (r.ok) return
      throw Object.assign(new Error(j.error || `The server answered ${r.status}`), { final: r.status < 500 })
    } catch (x: any) {
      // A dropped connection is worth another try. A clear no is not.
      if (stop.aborted || x.final || go === 3 || query.part === '0') throw x
      await new Promise(r => setTimeout(r, go * 1500))
    }
  }
}
/** Sends one file. Large ones go in pieces, so Cloudflare's limit per request does not matter. */
export const upload = async (
  file: File,
  path: string,
  replace: boolean,
  stop: AbortSignal,
  progress: (sent: number) => void,
) => {
  const more: Record<string, string> = { side: area.value, ...(replace ? { replace: '1' } : {}) } // the side it was started on, also when you switch meanwhile
  if (file.size <= PIECE) {
    await put({ path, ...more }, file, stop)
    return progress(file.size)
  }
  const id = [...crypto.getRandomValues(new Uint8Array(12))].map(b => b.toString(16).padStart(2, '0')).join('')
  const base = { path, upload: id, size: String(file.size), ...more }
  for (let at = 0, part = 1; at < file.size; at += PIECE, part++) {
    await put({ ...base, part: String(part) }, file.slice(at, at + PIECE), stop)
    progress(Math.min(file.size, at + PIECE))
  }
  await put({ ...base, part: '0' }, null, stop)
}
