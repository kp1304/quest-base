// Finding duplicates, merging them, and adding new contacts without making new duplicates.
import type { Contact, Contacts, Group } from './contact'
import { cleanContact, mailKey, nameKey, phoneKey } from './contact'

/** Two contacts with one of these in common are the same person. */
const keysOf = (c: Contact) => [
  ...c.phones
    .map(p => phoneKey(p.v))
    .filter(Boolean)
    .map(k => 'p' + k),
  ...c.emails.map(e => 'm' + mailKey(e.v)),
]
/** Contacts that share a number or mail address, then those that only share a name. Somebody in the
 *  first kind is left out of the second until that one is settled. */
export const findGroups = (all: Contacts): Group[] => {
  // Puts contacts with a shared key in one group, also when A shares with B and B with C. `up` points from
  // each contact to another one of its group, and top() follows that to the one that stands for the group.
  const unite = (ids: string[], keys: (c: Contact) => string[]) => {
    const up: Record<string, string> = Object.fromEntries(ids.map(i => [i, i]))
    const at = new Map<string, string[]>()
    const top = (i: string): string => {
      while (up[i] !== i) i = up[i] = up[up[i]]
      return i
    }
    for (const i of ids) for (const k of new Set(keys(all[i]))) at.has(k) ? at.get(k)!.push(i) : at.set(k, [i])
    for (const l of at.values())
      for (let a = 1; a < l.length; a++)
        for (let b = 0; b < a && b < 50; b++)
          if (!all[l[a]].apart.includes(l[b]) && !all[l[b]].apart.includes(l[a])) {
            up[top(l[a])] = top(l[b])
            break
          }
    const g = new Map<string, { ids: string[]; shared: Set<string> }>()
    for (const i of ids) {
      const t = top(i)
      g.has(t) ? g.get(t)!.ids.push(i) : g.set(t, { ids: [i], shared: new Set() })
    }
    for (const [k, l] of at) if (l.length > 1) for (const i of l) g.get(top(i))!.shared.add(k[0])
    return [...g.values()].filter(x => x.ids.length > 1)
  }
  const ids = Object.keys(all)
  const same = (l: string[]) => new Set(l.map(i => nameKey(all[i].name))).size === 1
  const sure = unite(ids, keysOf)
  const taken = new Set(sure.flatMap(g => g.ids))
  const maybe = unite(
    ids.filter(i => !taken.has(i)),
    c => (nameKey(c.name) ? ['n' + nameKey(c.name)] : []),
  )
  return [
    ...sure.map(g => ({
      ids: g.ids,
      sure: true,
      same: same(g.ids),
      why: g.shared.has('p')
        ? g.shared.has('m')
          ? 'Same number and mail address'
          : 'Same number'
        : 'Same mail address',
    })),
    ...maybe.map(g => ({ ids: g.ids, sure: false, same: true, why: 'Same name, different details' })),
  ]
}
/** One contact with everything from all of them. What does not fit in one box goes to the notes. */
export const merge = (list: Contact[], name = ''): Contact => {
  const best = [...list].sort(
    (a, b) =>
      +/\s/.test(b.name) - +/\s/.test(a.name) || b.phones.length + b.emails.length - a.phones.length - a.emails.length,
  )
  const main = name || best[0].name
  const all = (k: 'org' | 'bday' | 'address') => [...new Set(best.map(c => c[k]).filter(Boolean))]
  const [org, bday, address] = (['org', 'bday', 'address'] as const).map(all)
  const names = [...new Set(list.map(c => c.name))].filter(n => nameKey(n) !== nameKey(main))
  const notes = [...new Set(best.flatMap(c => (c.note ? [c.note] : [])))]
  return cleanContact({
    name: main,
    phones: best.flatMap(c => c.phones),
    emails: best.flatMap(c => c.emails),
    org: org[0],
    bday: bday[0],
    address: address[0],
    sources: list.flatMap(c => c.sources),
    apart: list.flatMap(c => c.apart),
    nc: list.flatMap(c => c.nc),
    left: list.every(c => c.left),
    area:
      new Set(list.map(c => c.area)).size === 1
        ? list[0].area
        : list.some(c => c.area === 'both')
          ? 'both'
          : list.map(c => c.area).find(Boolean) || '',
    note: [
      ...notes,
      names.length && 'Also known as: ' + names.join(', '),
      org[1] && 'Also at: ' + org.slice(1).join('; '),
      bday[1] && 'Other birthday: ' + bday.slice(1).join(', '),
      address[1] && 'Other address: ' + address.slice(1).join('; '),
    ]
      .filter(Boolean)
      .join('\n'),
  })!
}
/** Finds somebody who is already here: the same name, and every number and mail address. */
export const finder = (all: Contacts, save: Contacts) => {
  const at = new Map<string, string[]>()
  const note = (i: string, c: Contact) => at.set(nameKey(c.name), [...(at.get(nameKey(c.name)) || []), i])
  for (const [i, c] of Object.entries(all)) if (!c.hidden) note(i, c)
  const find = (c: Contact) => {
    const keys = keysOf(c)
    return (at.get(nameKey(c.name)) || []).find(i => {
      const have = keysOf(save[i] || all[i])
      return keys.every(k => have.includes(k)) && (keys.length || !have.length)
    })
  }
  return { find, note }
}
/** What to save when these come in. Somebody who is already here with the same details is not added again. */
export const plan = (all: Contacts, incoming: Contact[], source: string, id: () => string, area = '') => {
  const save: Contacts = {}
  const { find, note } = finder(all, save)
  let known = 0
  for (const c of incoming) {
    const old = find(c)
    if (old) {
      known++
      const o = save[old] || all[old]
      const sources = [...new Set([...o.sources, source])]
      if (sources.length !== o.sources.length) save[old] = { ...o, sources }
      continue
    }
    const n = id()
    save[n] = { ...c, sources: [source], area }
    note(n, c)
  }
  return { save, known, fresh: Object.keys(save).filter(i => !all[i]).length }
}
