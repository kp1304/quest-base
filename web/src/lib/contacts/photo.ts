// Pictures of people. The server keeps a small square one of each, and a contact only has its number. The
// browser makes them small, so the server needs no program for pictures.
import { api } from '../api'
import { readBase64url } from '../base64'
import { SERVER } from '../route'

/** Wide enough for the largest place that shows one, on a sharp screen. */
export const PHOTO_SIZE = 320
export const photoUrl = (id: string) => `${SERVER}/files.php?photo=${id}`

/** Draws a picture so that it fills a square. At zoom 1 it just fits; x and y are its middle, from 0 to 1. */
export const drawPhoto = (canvas: HTMLCanvasElement, p: ImageBitmap, zoom = 1, x = 0.5, y = 0.5) => {
  canvas.width = canvas.height = PHOTO_SIZE
  const g = canvas.getContext('2d')!
  const side = Math.min(p.width, p.height) / zoom
  g.fillStyle = '#fff' // for what is see-through
  g.fillRect(0, 0, PHOTO_SIZE, PHOTO_SIZE)
  g.imageSmoothingQuality = 'high'
  g.drawImage(p, (p.width - side) * x, (p.height - side) * y, side, side, 0, 0, PHOTO_SIZE, PHOTO_SIZE)
}
export const photoData = (canvas: HTMLCanvasElement) => canvas.toDataURL('image/jpeg', 0.85).split(',')[1]
export const sendPhoto = (id: string, data: string) => api({ op: 'contact_photo', id, data })
/** Makes a picture small. Empty when the browser cannot open it. */
const shrink = async (b: BlobPart) => {
  try {
    const canvas = document.createElement('canvas')
    const p = await createImageBitmap(new Blob([b], { type: 'image/jpeg' })) // it looks for itself what kind it is
    drawPhoto(canvas, p)
    p.close()
    return photoData(canvas)
  } catch {
    return ''
  }
}
/** Does this for everything in a list, a few at a time. */
const each = async <T>(l: T[], work: (x: T) => Promise<unknown>) => {
  const todo = [...l]
  const next = async () => {
    while (todo.length) await work(todo.shift()!)
  }
  await Promise.all([next(), next(), next(), next()])
}
/** New pictures from Nextcloud: the server has them as they came, and gets a small one back. */
export const takePhotos = (ids: string[]) =>
  each(ids, async id => {
    const r = await fetch(photoUrl(id) + '&raw=1')
    if (r.status === 404) return // another open page was first
    if (!r.ok) throw new Error('A photo could not be read')
    await sendPhoto(id, await shrink(await r.arrayBuffer()))
  })
/** Pictures that were in a file. */
export const sendPhotos = (pictures: [string, string][]) =>
  each(pictures, async ([id, data]) => {
    let small = ''
    try {
      small = await shrink(readBase64url(data))
    } catch {} // not a picture after all
    await sendPhoto(id, small)
  })
/** The pictures themselves, for a file that other programs can read. */
export const readPhotos = async (ids: string[]) => {
  const all = new Map<string, string>()
  await each([...new Set(ids.filter(Boolean))], async id => {
    const r = await fetch(photoUrl(id))
    if (!r.ok) return
    const b = new Uint8Array(await r.arrayBuffer())
    all.set(id, btoa(Array.from(b, x => String.fromCharCode(x)).join('')))
  })
  return all
}
