// Your calendar on the dashboard: the last 5 days and the next 25. The events come from your
// Nextcloud, which your phones and computers can use too. See calendar.php.
import { computed, reactive } from 'vue'
import { api } from './api'
import { bounds, hm, move } from './day'
import { dayOf, today } from './model'
import { area } from './route'
import { app } from './store'

export const BACK = 5
export const AHEAD = 25
/** A whole day, as 2026-12-31, or a time in Unix seconds. */
type Moment = string | number
export interface Event {
  name: string
  place: string
  from: Moment
  to: Moment
  cal: number
}
export interface Calendar {
  name: string
  colour: string
}
/** One event on one of its days. */
export interface Shown extends Event {
  id: string
  day: string
  time: string
  colour: string
  calendar: string
  past: boolean
}

const blank = () => ({
  side: '',
  on: false,
  shared: false,
  loaded: false,
  trouble: '',
  base: '',
  user: '',
  day: today(),
  now: Date.now() / 1000,
  calendars: [] as Calendar[],
  events: [] as Event[],
})
export const calendar = reactive(blank())

let asked = 0
export const loadCalendar = async () => {
  if (app.mode !== 'server') return
  const side = area.value
  const mine = ++asked
  const day = today()
  if (calendar.side !== side) Object.assign(calendar, blank(), { side })
  Object.assign(calendar, { day, now: Date.now() / 1000 })
  try {
    const j = await api({ op: 'calendar', from: bounds(move(day, -BACK)).from, to: bounds(move(day, AHEAD)).to }, side)
    if (mine === asked) Object.assign(calendar, { shared: false, ...j, loaded: true, trouble: '' })
  } catch (x: any) {
    // What was read before stays. Not being signed in is told elsewhere.
    if (mine === asked && !x.login) Object.assign(calendar, { loaded: true, trouble: x.message || String(x) })
  }
}

const isDay = (m: Moment): m is string => typeof m === 'string'
/** An event that ends at midnight is not on the next day. */
const lastDay = (e: Event) => (isDay(e.to) ? e.to : dayOf(Math.max(e.from as number, e.to - 1)))
const timeOn = (e: Event, day: string) => {
  if (isDay(e.from) || isDay(e.to)) return 'All day'
  const starts = dayOf(e.from) === day
  const ends = lastDay(e) === day
  return starts && ends
    ? e.to > e.from
      ? `${hm(e.from)} to ${hm(e.to)}`
      : hm(e.from)
    : starts
      ? `From ${hm(e.from)}`
      : ends
        ? `Until ${hm(e.to)}`
        : 'All day'
}
/** Every event on each of its days, whole days first, then by time. */
export const spread = (events: Event[], calendars: Calendar[], day: string, now: number): Shown[] => {
  const first = move(day, -BACK)
  const last = move(day, AHEAD)
  const out: Shown[] = []
  events.forEach((e, i) => {
    const begin = isDay(e.from) ? e.from : dayOf(e.from)
    const end = lastDay(e)
    for (let d = begin < first ? first : begin; d <= end && d <= last; d = move(d, 1))
      out.push({
        ...e,
        id: `${i}-${d}`,
        day: d,
        time: timeOn(e, d),
        colour: calendars[e.cal]?.colour || 'var(--muted-foreground)',
        calendar: calendars[e.cal]?.name || '',
        past: d < day || (!isDay(e.to) && e.to <= now && end === d),
      })
  })
  const at = (e: Shown) => (isDay(e.from) ? 0 : e.from)
  return out.sort((a, b) => a.day.localeCompare(b.day) || at(a) - at(b) || a.name.localeCompare(b.name))
}
export const shown = computed(() => spread(calendar.events, calendar.calendars, calendar.day, calendar.now))
/** The days in view, from Monday to Sunday. Those outside the 5 and 25 days are left empty. */
export const grid = computed(() => {
  const first = move(calendar.day, -BACK)
  const blanks = (new Date(`${first}T12:00`).getDay() + 6) % 7
  return { blanks, days: Array.from({ length: BACK + AHEAD + 1 }, (_, i) => move(first, i)) }
})
export const weekday = (day: string) => {
  const n = Math.round((Date.parse(day) - Date.parse(calendar.day)) / 864e5)
  const name = new Date(`${day}T12:00`).toLocaleDateString('en', { weekday: 'long' })
  return n === 0 ? 'Today' : n === 1 ? 'Tomorrow' : n === -1 ? 'Yesterday' : name
}
/** There is nothing to show on the work side when it is a folder of your personal Nextcloud. */
export const hasCalendar = computed(() => calendar.loaded && !calendar.shared)
export const next = computed(() => shown.value.filter(e => !e.past))
export const eventSoon = computed(() => next.value.some(e => e.day <= move(calendar.day, 1)))
