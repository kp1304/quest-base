// Following Nextcloud: what changes there is taken over here. Nothing is ever written to Nextcloud.
import type { Card, Contact, Contacts } from './contact'
import { api } from '../api'
import { hash } from '../model'
import { cardOf, cleanContact, fillIn, KEYS, LISTS, nameKey, TEXT_KEYS } from './contact'
import { finder } from './merge'
import { readCardsById } from './read'
import { loadContacts, sendContacts } from './keep'
import { takePhotos } from './photo'

const isSame = (a: any, b: any) => JSON.stringify(a) === JSON.stringify(b)
/** Takes over what changed in Nextcloud between was and now. What you changed here yourself stays. */
const takeOver = (c: Contact, was: Card, now: Card): Contact => {
  const n: any = { ...c, left: false, nc: c.nc.map(x => (x === was ? now : x)) }
  for (const k of TEXT_KEYS) if (now[k] !== was[k] && (c[k] === was[k] || !c[k])) n[k] = now[k]
  for (const k of LISTS) {
    const by = (l: any[]) => new Map<string, any>(l.map(x => [KEYS[k](x), x]))
    const old = by(was[k])
    const fresh = by(now[k])
    const here = by(c[k])
    const others = new Set(c.nc.filter(x => x !== was).flatMap(x => [...by(x[k]).keys()])) // a merged contact has more than one card
    n[k] = [
      ...[...here].flatMap(([i, w]) => {
        if (!old.has(i)) return [w] // you added it here
        if (!fresh.has(i)) return others.has(i) ? [w] : [] // it was removed there
        return isSame(w, old.get(i)) ? [fresh.get(i)] : [w] // changed there, unless you changed it here
      }),
      ...[...fresh].filter(([i]) => !old.has(i) && !here.has(i)).map(([, w]) => w), // it is new there
    ]
  }
  return cleanContact(n) || c
}
export const SOURCE = 'Nextcloud'
/** What to save and drop so that this list follows Nextcloud. Somebody who is gone there is only marked, never removed. */
export const follow = (all: Contacts, cards: [string, Contact][], side: string) => {
  const save: Contacts = {}
  const drop: string[] = []
  const { find, note } = finder(all, save)
  const at = new Map<string, string>()
  const seen = new Set<string>()
  const mine = side + ':'
  for (const [i, c] of Object.entries(all)) for (const x of c.nc) at.set(x.id, i)
  for (const [uid, c] of cards) {
    const card = cardOf((mine + (uid || nameKey(c.name))).slice(0, 300), c)
    const linked = at.get(card.id)
    if (seen.has(card.id)) continue
    seen.add(card.id)
    if (linked) {
      const o = save[linked] || all[linked]
      const was = o.nc.find(x => x.id === card.id)!
      if (!o.hidden && (o.left || !isSame(was, card))) save[linked] = takeOver(o, was, card)
      continue
    }
    const own = 'nc-' + hash(card.id)
    const i = find(c) || own
    const o = save[i] || all[i]
    save[i] = o
      ? {
          ...fillIn(o, card),
          nc: [...o.nc, card],
          left: false,
          hidden: false,
          sources: [...new Set([...o.sources, SOURCE])],
        }
      : { ...c, nc: [card], sources: [SOURCE], area: side }
    if (!o) note(i, c)
  }
  for (const i of Object.keys(all)) {
    const c = save[i] || all[i]
    const rest = c.nc.filter(x => !x.id.startsWith(mine) || seen.has(x.id))
    if (rest.length === c.nc.length) continue
    if (rest.length) save[i] = { ...c, nc: rest }
    else if (c.hidden) {
      drop.push(i)
      delete save[i]
    } else if (!c.left) save[i] = { ...c, left: true }
  }
  return { save, drop }
}
export interface Follow {
  can: boolean
  on: boolean
  at: number
  trouble: string
}
let following = false
/** Reads Nextcloud and saves what changed there. With due, the server first checks that no other page is doing it. */
export const followNextcloud = async (side: string, due = false): Promise<boolean> => {
  if (following) return false
  following = true
  try {
    const { text, skip, photos } = await api({ op: 'contacts_nc', due }, side)
    if (skip) return false
    const cards = readCardsById(text)
    await takePhotos(photos)
    const all = await loadContacts() // after the slow part, so that it is as new as possible
    if (!cards.length && Object.values(all).some(c => c.nc.some(x => x.id.startsWith(side + ':'))))
      throw new Error('Nextcloud gave no contacts at all, so nothing was changed')
    const { save, drop } = follow(all, cards, side)
    if (Object.keys(save).length || drop.length) await sendContacts(save, drop)
    await api({ op: 'contacts_followed', error: '' }, side)
    return true
  } catch (x: any) {
    await api({ op: 'contacts_followed', error: x.message }, side).catch(() => {})
    throw x
  } finally {
    following = false
  }
}
