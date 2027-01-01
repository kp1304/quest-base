// The calendar of a month: one square per day.
import type { Row } from '../model'
import type { Window } from './types'
import { biggest, groupOf, kindOf } from './groups'
import { daysIn } from './time'

/** What the server says about a month. An hour is [day, host, hour, name, seconds]. */
export interface Month {
  days: { day: string; host: string; seconds: number }[]
  names: (Omit<Window, 'seconds'> & { id: number })[]
  hours: [string, string, number, number, number][]
  phones: { day: string; device: string }[]
  first: { hosts: { host: string; day: string }[]; devices: { device: string; at: number | null }[] }
}
export interface Cell {
  day: string
  seconds: number
  hours: ({ kind: string; seconds: number } | null)[]
  out: boolean
}
/** One square per day: how long, what each hour was mostly for, and if a phone reported a place. */
export const cells = (
  month: string,
  m: Month | undefined,
  hosts: (host: string) => boolean,
  devices: string[],
  rules: Row[],
): Cell[] => {
  const kinds = new Map(m?.names.map(n => [n.id, kindOf(groupOf(n, rules))]))
  const sums = new Map<string, Record<string, number>[]>()
  for (const [day, host, hour, name, s] of m?.hours || []) {
    if (!hosts(host)) continue
    if (!sums.has(day))
      sums.set(
        day,
        Array.from({ length: 24 }, () => ({})),
      )
    const h = sums.get(day)![hour]
    const k = kinds.get(name) || 'rest'
    h[k] = (h[k] || 0) + s
  }
  return daysIn(month).map(day => ({
    day,
    seconds: (m?.days || []).filter(x => x.day === day && hosts(x.host)).reduce((n, x) => n + x.seconds, 0),
    hours: (sums.get(day) || []).map(h => {
      const l = biggest(h)
      return l.length
        ? {
            kind: l[0][0],
            seconds: Math.min(
              3600,
              l.reduce((n, x) => n + x[1], 0),
            ),
          }
        : null
    }),
    out: !!m?.phones.some(p => p.day === day && devices.includes(p.device)),
  }))
}
