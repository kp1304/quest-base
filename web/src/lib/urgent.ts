// What waits for you, sorted by how urgent it is. The dashboard shows it and orders its parts by it.
import { computed } from 'vue'
import { eventSoon, hasCalendar, next } from './calendar'
import type { Row } from './model'
import { dateOf, days, isDone, nudgeOf } from './model'
import { needy, offline, standbyLate, stopped, stuck } from './servers'
import { app, coming, isHere, quests, unsorted } from './store'

export type Need =
  | { id: string; kind: 'drive'; drive: { id: string; name: string; state: string } }
  | { id: string; kind: 'standby' }
  | { id: string; kind: 'machine' | 'item'; item: Row }

/** The quest with the big card: the main one with the first date. */
export const mainQuest = computed(() => quests.value.find(q => q.line === 'main' && !isDone(q) && isHere(q)))
const left = (x: Row) => days(dateOf(x))
/** Other quests that are late or due this week. They wait among the rest, not in their own list. */
export const pressing = computed(() =>
  quests.value.filter(q => q !== mainQuest.value && isHere(q) && !isDone(q) && q.due && left(q) <= 7),
)
const due = computed(() => [...coming.value, ...pressing.value].sort((a, b) => left(a) - left(b)))

const items = (l: Row[]): Need[] => l.map(item => ({ id: item.id, kind: 'item', item }))
const machines = (now: boolean): Need[] =>
  needy.value
    .filter(g => (!!offline(g) || stuck(g)) === now)
    .map(item => ({ id: `m-${item.id}`, kind: 'machine', item }))
const drives = (bad: boolean): Need[] =>
  app.sick.filter(d => (d.state === 'bad') === bad).map(drive => ({ id: `d-${drive.id}`, kind: 'drive', drive }))
// Long lists are cut off, but never something you are being reminded of. What is left out is counted.
const SHOW = 4
export const needGroups = computed(() => {
  const broken = stopped.value.slice(0, SHOW)
  const later = due.value.filter(x => left(x) > 7)
  const shown = later.filter((x, i) => i < SHOW || nudgeOf(x))
  return [
    // what no longer works, then what is late, today or tomorrow
    {
      id: 'now',
      name: 'Now',
      list: [
        ...drives(true),
        ...machines(true),
        ...items(broken),
        ...(standbyLate.value ? [{ id: 'standby', kind: 'standby' } as Need] : []),
        ...items(due.value.filter(x => left(x) <= 1)),
      ],
      more: stopped.value.length - broken.length,
      page: 'servers' as const,
    },
    // what still works, but should not wait long, goes after what has a date
    {
      id: 'week',
      name: 'This week',
      list: [...items(due.value.filter(x => left(x) > 1 && left(x) <= 7)), ...machines(false), ...drives(false)],
      more: 0,
      page: 'upkeep' as const,
    },
    {
      id: 'month',
      name: 'Later this month',
      list: items(shown),
      more: later.length - shown.length,
      page: 'upkeep' as const,
    },
  ]
    .filter(g => g.list.length)
    .map(g => ({ ...g, count: g.list.length + g.more }))
})

/** A part with nothing in it goes to the very bottom, below the shelves, until there is something in it. */
export const NOTHING = 9
/** How urgent each part of the dashboard is: the lowest number goes on top. */
export const needsRank = computed(
  () =>
    (({ now: 0, week: 2, month: 5 }) as Record<string, number>)[needGroups.value[0]?.id] ??
    (unsorted.value.length ? 6 : NOTHING),
)
export const questsRank = computed(() => {
  if (!quests.value.some(q => isHere(q) && !isDone(q) && !pressing.value.includes(q))) return NOTHING
  const m = mainQuest.value
  const n = m?.due ? left(m) : 99
  return n <= 1 ? 1 : n <= 7 ? 3 : 4
})
export const newsRank = (danger: boolean) => (danger ? 3.5 : 6.5)
export const calendarRank = computed(() =>
  !hasCalendar.value || !next.value.length ? NOTHING : eventSoon.value ? 2.5 : 4.5,
)
