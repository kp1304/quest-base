// What you can do with an item. Each of these works out the new item and hands it to change().
import type { Edit } from '../ai'
import { computed } from 'vue'
import { api } from '../api'
import { addMonths, AREAS, clean, dateOf, endOf, finish, isAuto, isDone, LINES, nudgeOf, today, TYPES } from '../model'
import { rememberPhone } from '../phone'
import { app } from './app'
import { isHere, keys, linkedTo, rows, upkeep } from './items'
import { change } from './save'

/** Finishes an item, or reopens a finished one. */
export const toggleDone = (id: string) => {
  const v = app.items[id]
  if (!v) return
  if ((v.t === 'quest' && isDone(v)) || v.closed)
    return change([[id, { ...v, done: '', closed: '' }]], `Reopened ${v.name}.`)
  const n = finish(v)
  change(
    [[id, n]],
    v.t === 'quest'
      ? `${LINES[v.line]} complete: ${v.name}`
      : `${v.name} done.${n.closed ? '' : ' Next: ' + n.due + '.'}`,
  )
}
/** Stops a reminder until its next moment, see nudgeOf. */
export const putOff = (id: string) => {
  const v = app.items[id]
  const n = nudgeOf(v)
  if (n)
    change(
      [[id, { ...v, later: n.key }]],
      n.left > 1 ? `You will hear about ${v.name} again before it ends.` : `Put away. ${v.name} stays under Upkeep.`,
    )
}
/** Renewed: it now runs for one more period. A reminder is simply done. */
export const renew = (id: string) => {
  if (app.items[id]?.t === 'upkeep') return toggleDone(id)
  const v = app.items[id]
  const expires = addMonths(endOf(v) || today(), v.every)
  change([[id, { ...v, expires }]], `${v.name} now runs until ${expires}.`)
}
/** SSH keys nobody is reminded about, and a yearly reminder for all of them in one go. */
export const quietKeys = computed(() => keys.value.filter(k => !k.every && isHere(k)))
export const remindKeys = () =>
  change(
    quietKeys.value.map(({ id, ...k }): Edit => [id, { ...k, made: k.made || today(), every: 12 } as any]),
    'You will be reminded once a year.',
  )
export const checkKey = (id: string) => {
  const v = app.items[id]
  const n = { ...v, made: today() }
  change([[id, n]], `${v.name} is checked. Next: ${dateOf(n)}.`)
}
/** Renewal reminders from before, whose date belongs on the domain, licence or server itself. */
export const movable = computed(() => {
  const seen = new Set<string>()
  return upkeep.value.filter(u => {
    const a = app.items[u.asset]
    return (
      u.kind === 'renewal' &&
      a?.t === 'asset' &&
      ['domain', 'license', 'server'].includes(a.kind) &&
      !a.term &&
      !a.expires &&
      !seen.has(u.asset) &&
      !!seen.add(u.asset)
    )
  })
})
export const moveRenewals = () =>
  change(
    movable.value.flatMap((u): Edit[] => {
      const a = app.items[u.asset]
      return [
        [
          u.asset,
          clean(
            'asset',
            { term: 'manual', expires: u.due, every: u.every, note: [a.note, u.note].filter(Boolean).join('\n') },
            a,
          ),
        ],
        [u.id, null],
      ]
    }),
    'Moved the dates onto the items themselves.',
  )
export const tickStep = (id: string, i: number, done: boolean) => {
  const v = app.items[id]
  const steps = v.steps.map((s: any, n: number) => (n === i ? { ...s, d: done } : s))
  change([[id, { ...v, steps }]], done ? `Step done: ${steps[i].n}.` : 'Step reopened.')
}
export const removeItem = (id: string) => {
  const v = app.items[id]
  const ed: Edit[] = [[id, null]]
  if (!v) return
  if (v.t === 'asset') {
    for (const { id: i, ...u } of linkedTo(id).concat(rows('upkeep').filter(x => x.asset === id && x.closed)))
      ed.push([i, { ...u, asset: '' } as any])
    if (app.mode === 'server' && isAuto(v.host)) api({ op: 'phone_off', host: v.host }).catch(() => {})
  }
  change(ed, `Deleted ${v.name}.`)
}
export const saveItem = (id: string, type: string, fields: any, isNew: boolean) => {
  const n = clean(type, fields, app.items[id] || {})
  if (fields.thisPhone) rememberPhone(id)
  change([[id, n]], `${isNew ? 'Added' : 'Saved'} ${n.name}.`)
}

/** To the personal or the work side. */
export const putOn = (ids: string[], side: string) =>
  change(
    ids.map((id): Edit => [id, { ...app.items[id], area: side }]),
    `${ids.length > 1 ? `${ids.length} things are` : `${app.items[ids[0]].name} is`} now under ${AREAS[side]}.`,
  )

/* backup */
export const backup = () => JSON.stringify(app.items)
export const restore = (text: string) => {
  const j = JSON.parse(text)
  const ed = Object.entries<any>(j)
    .filter(([i, v]) => /^[\w-]{1,60}$/.test(i) && TYPES.includes(v?.t))
    .map(([i, v]): Edit => [i, clean(v.t, v)])
  if (!ed.length) throw new Error('empty')
  change(ed, `Loaded ${ed.length} items.`)
}
