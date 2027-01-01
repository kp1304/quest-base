// Reading the items: lists that stay right by themselves. A computed() is worked out again when the items
// it uses change, and not more often, so pages can use these lists freely.
import type { Item, Items, Lamp, Row } from '../model'
import { computed, toRaw } from 'vue'
import {
  areaOf,
  dateOf,
  endOf,
  endText,
  isDone,
  isTermed,
  rowsOf,
  SERVICE_KINDS,
  SIDED,
  stateOf,
  TYPES,
  when,
} from '../model'
import { onSide } from '../route'
import { readScan } from '../scans'
import { app } from './app'

/** All items of one type, like a WHERE on that type. */
export const rows = (type: string) => rowsOf(app.items, type)

export const gear = computed(() => rows('asset'))
export const services = computed(() =>
  rows('service').sort(
    (a, b) => SERVICE_KINDS.indexOf(a.kind) - SERVICE_KINDS.indexOf(b.kind) || a.name.localeCompare(b.name),
  ),
)
export const keys = computed(() => rows('key'))
export const quests = computed(() =>
  rows('quest').sort((a, b) => +isDone(a) - +isDone(b) || (a.due || '9').localeCompare(b.due || '9')),
)
export const upkeep = computed(() =>
  rows('upkeep')
    .filter(u => !u.closed)
    .sort((a, b) => (a.due || '9').localeCompare(b.due || '9')),
)
export const places = computed(() => rows('place'))
export const rules = computed(() => rows('app'))
export const scans = computed(() =>
  rows('scan').filter(x => {
    try {
      return !!readScan(toRaw(x).data)
    } catch {
      return false
    }
  }),
)
/** Licences, domains and rented servers, the ones that run out first on top. */
export const licences = computed(() =>
  gear.value
    .filter(isTermed)
    .sort((a, b) =>
      (endOf(a) || (a.term === 'perpetual' ? '9999' : '999')).localeCompare(
        endOf(b) || (b.term === 'perpetual' ? '9999' : '999'),
      ),
    ),
)
/** Everything with a date, soonest first. */
export const dated = computed(() =>
  [...upkeep.value, ...licences.value, ...keys.value.filter(k => k.every)].sort((a, b) =>
    (dateOf(a) || '9').localeCompare(dateOf(b) || '9'),
  ),
)
/** Of those, what is in the next 30 days or already past it. */
export const coming = computed(() => dated.value.filter(x => ['late', 'soon'].includes(stateOf(x))))
export const comingText = (id: string) => {
  const x = coming.value.find(y => y.id === id || y.asset === id)
  return !x ? '' : x.t === 'asset' ? endText(x) : when(dateOf(x))
}
/** The worst state of a machine and everything that belongs to it. */
export const lampOf = (id: string): Lamp => {
  const states = [
    ...upkeep.value.filter(u => u.asset === id),
    ...keys.value.filter(k => k.asset === id),
    ...(app.items[id] ? [app.items[id]] : []),
  ].map(stateOf)
  return (['late', 'soon', 'ask'] as Lamp[]).find(x => states.includes(x)) || 'ok'
}
export const nameOf = (id?: string) => (id && app.items[id]?.t === 'asset' && app.items[id].name) || ''
export const linkedTo = (id: string) => TYPES.flatMap(rows).filter(x => x.asset === id && !x.closed)

/* personal and work */
export const sideOf = (x?: Item) => areaOf(x, app.items)
export const isHere = (x: Item) => onSide(sideOf(x))
/** A computer that reports, by its name: it is on the side of the gear it belongs to. */
export const hostHere = (host: string) => {
  const g = gear.value.find(x => x.host === host)
  return g ? isHere(g) : onSide('')
}
export const trackerHere = (t: { asset?: string }) => onSide(sideOf(app.items[t.asset || '']))
/** Late things on the other side, so changing sides never hides something that has run out. */
export const lateElsewhere = computed(() => dated.value.filter(x => stateOf(x) === 'late' && !isHere(x)).length)
const current = (x: Row) => !x.closed && !(x.t === 'quest' && isDone(x)) && x.state !== 'gone'
export const sortable = computed(() => SIDED.flatMap(rows).filter(current))
export const unsorted = computed(() => sortable.value.filter(x => !sideOf(x)))

/** The items of the side you are on. The AI only gets to see these. */
export const here = (): Items => Object.fromEntries(Object.entries(app.items).filter(([, v]) => isHere(v)))
