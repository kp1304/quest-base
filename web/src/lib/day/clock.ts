// The clock: the 24 hours of a day, in quarters.
import type { Row } from '../model'
import type { Slot } from './types'
import { biggest, groupOf, kindOf } from './groups'

export interface Quarter {
  kind: string
  seconds: number
  groups: Record<string, number>
  apps: [string, number][]
}
export interface Block {
  kind: string
  from: number
  to: number
  apps: string[]
}
export const clockTime = (slot: number) =>
  `${String(Math.floor(slot / 4)).padStart(2, '0')}:${String((slot % 4) * 15).padStart(2, '0')}`
/** What each quarter of an hour was mostly used for. `name` says what to call it. */
export const quarters = (list: Slot[], rules: Row[], name: (x: Slot) => string): (Quarter | null)[] => {
  const out: (Quarter | null)[] = Array(96).fill(null)
  for (let i = 0; i < 96; i++) {
    const here = list.filter(x => x.slot === i)
    const kinds: Record<string, number> = {}
    const apps: Record<string, number> = {}
    const groups: Record<string, number> = {}
    for (const x of here) {
      const g = groupOf(x, rules)
      const k = kindOf(g)
      const n = name(x)
      groups[g] = (groups[g] || 0) + x.seconds
      kinds[k] = (kinds[k] || 0) + x.seconds
      apps[n] = (apps[n] || 0) + x.seconds
    }
    const seconds = here.reduce((n, x) => n + x.seconds, 0)
    if (seconds >= 30)
      out[i] = { kind: biggest(kinds)[0][0], seconds: Math.min(900, seconds), groups, apps: biggest(apps) }
  }
  return out
}
/** Quarters of the same kind in a row become one stretch. One empty quarter does not break it. */
export const blocks = (q: (Quarter | null)[]): Block[] => {
  const out: (Block & { sum: Record<string, number> })[] = []
  q.forEach((x, i) => {
    if (!x) return
    let b = out.at(-1)
    if (!b || b.kind !== x.kind || i - b.to > 1) out.push((b = { kind: x.kind, from: i, to: i, apps: [], sum: {} }))
    b.to = i + 1
    for (const [n, s] of x.apps) b.sum[n] = (b.sum[n] || 0) + s
  })
  return out.map(({ sum, ...b }) => ({
    ...b,
    apps: biggest(sum)
      .slice(0, 2)
      .map(x => x[0]),
  }))
}
