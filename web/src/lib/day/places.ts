// The points a phone sent become stays: where you were, and how long.
import type { Row } from '../model'
import type { Point } from './types'

export interface Stay {
  device: string
  lat: number
  lon: number
  from: number
  to: number
  open: boolean
  points: number
}

/** Metres between two points. */
export const metres = (a: { lat: number; lon: number }, b: { lat: number; lon: number }) => {
  const r = Math.PI / 180
  const x = (b.lon - a.lon) * r * Math.cos(((a.lat + b.lat) / 2) * r)
  const y = (b.lat - a.lat) * r
  return Math.hypot(x, y) * 6371000
}
/** Phones only report after moving, so a stay lasts until the first point somewhere else. */
export const stays = (points: Point[], from: number, to: number, now = Date.now() / 1000): Stay[] => {
  const out: Stay[] = []
  for (const device of new Set(points.map(p => p.device))) {
    // A very rough fix would look like a trip across town.
    const list = points.filter(p => p.device === device && (p.acc ?? 0) <= 1000).sort((a, b) => a.at - b.at)
    const groups: Stay[] = []
    for (const p of list) {
      const g = groups.at(-1)
      if (g && metres(g, p) <= Math.max(200, Math.min(500, p.acc || 0))) {
        g.lat += (p.lat - g.lat) / ++g.points
        g.lon += (p.lon - g.lon) / g.points
        g.to = p.at
      } else {
        if (g) g.to = p.at
        groups.push({ device, lat: p.lat, lon: p.lon, from: p.at, to: p.at, open: false, points: 1 })
      }
    }
    const last = groups.at(-1)
    if (last && last.to < to) {
      last.open = true
      last.to = Math.min(now, to)
    }
    out.push(
      ...groups
        .filter(g => g.to > from && g.from < to)
        .map(g => ({ ...g, from: Math.max(g.from, from), to: Math.min(g.to, to) })),
    )
  }
  return out.filter(g => g.to - g.from >= 600 || g.open).sort((a, b) => a.from - b.from)
}
export const placeAt = (at: { lat: number; lon: number }, places: Row[]) =>
  places
    .map(p => ({ p, m: metres(at, p as any) }))
    .filter(x => x.m <= (x.p.r || 150) + 50)
    .sort((a, b) => a.m - b.m)[0]?.p
export const placeName = (at: { lat: number; lon: number }, places: Row[]) =>
  placeAt(at, places)?.name || 'Unnamed place'
