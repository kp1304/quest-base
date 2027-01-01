// What runs out or comes back, and when to say so: licences, domains, rented servers, reminders, SSH keys.
import type { Item } from './types'
import { addMonths, dateText, days, when } from './dates'

/** The colour of the light: past it, within 30 days, no date yet, or fine. */
export type Lamp = 'late' | 'soon' | 'ask' | 'ok'

/* Licences, domains and rented servers are things you own for a while, not tasks. */
export const TERMS: Record<string, string> = {
  manual: 'I renew it myself',
  auto: 'Renews by itself',
  ends: 'Ends on a date',
  perpetual: 'Perpetual, never ends',
}
export const isTermed = (v: Item) => v.t === 'asset' && (['domain', 'license'].includes(v.kind) || !!v.term)
/** The date it runs until. One that renews by itself moves on without anybody touching it. */
export const endOf = (v: Item): string => {
  if (v.term === 'perpetual' || !v.expires) return ''
  let d = v.expires
  if (v.term === 'auto' && v.every) for (let n = 1; days(d) < 0 && n < 1200; n++) d = addMonths(v.expires, v.every * n)
  return d
}
export const endText = (v: Item) => {
  const d = endOf(v)
  const n = d ? days(d) : 0
  return !d || n > 60
    ? ''
    : n < 0
      ? `ended ${-n} day${n === -1 ? '' : 's'} ago`
      : `${v.term === 'auto' ? 'renews' : 'ends'} ${when(d).toLowerCase()}`
}
/** When an SSH key should be looked at again. */
export const keyDue = (v: Item): string => (v.made && v.every ? addMonths(v.made, v.every) : '')
/** The one date that matters for any item: due, runs until, or replace by. */
export const dateOf = (v: Item): string => (v.t === 'asset' ? endOf(v) : v.t === 'key' ? keyDue(v) : v.due || '')
export const stateOf = (x: Item): Lamp => {
  if (x.t === 'key' && !x.every) return 'ok' // no reminder wanted
  if (x.t === 'asset' && (!isTermed(x) || x.term === 'perpetual')) return 'ok'
  const d = dateOf(x)
  if (x.term === 'ends' && d && days(d) < -30) return 'ok' // over and done with
  return !d ? 'ask' : days(d) < 0 ? 'late' : days(d) <= 30 ? 'soon' : 'ok'
}
/* Something that runs out is pointed out four times: a month, a week, five days and a day before.
   That goes for licences, domains and rented servers, and for a warranty or other renewal reminder.
   Perpetual things never are, and what renews by itself only needs a look, so it stays in the list. */
export const NUDGES: [number, string][] = [
  [1, '1 day'],
  [5, '5 days'],
  [7, '1 week'],
  [30, '1 month'],
]
export const NUDGE_TEXT = [...NUDGES]
  .reverse()
  .map(n => n[1])
  .join(', ')
  .replace(/, (?=[^,]*$)/, ' and ')
const nudged = (v: Item) =>
  v.t === 'upkeep' ? v.kind === 'renewal' && !v.closed : isTermed(v) && !['auto', 'perpetual'].includes(v.term)
/** The reminder that counts now, or nothing. Putting it off lasts until the next one. */
export const nudgeOf = (v: Item): { key: string; left: number } | null => {
  if (!nudged(v)) return null
  const d = dateOf(v)
  const left = d ? days(d) : 99
  const step = left < 0 ? 0 : NUDGES.find(n => left <= n[0])?.[0]
  const key = `${d}:${step}`
  return !d || step === undefined || left < -30 || v.later === key ? null : { key, left }
}
/** The dates it will be pointed out on. */
export const nudgeDates = (v: Item): string[] =>
  !nudged(v) || !dateOf(v)
    ? []
    : [...NUDGES].reverse().map(n => dateText(new Date(new Date(dateOf(v) + 'T12:00').getTime() - n[0] * 864e5)))
