// What a contact looks like, and how two of them are compared.
/** A way to reach somebody: a number or an address, and what it is for. */
export interface Way {
  v: string
  label: string
}
export interface Address {
  label: string
  street: string
  city: string
  region: string
  zip: string
  country: string
}
/** Details of one line, and how long they may be. They have the same names as the boxes in ContactDialog. */
export const TEXTS = {
  name: 200,
  prefix: 60,
  first: 100,
  middle: 100,
  last: 100,
  suffix: 60,
  nick: 100,
  org: 200,
  dept: 200,
  title: 200,
  role: 200,
  bday: 10,
  anniversary: 10,
  gender: 20,
  lang: 40,
  zone: 60,
  /** The number of a picture on the server. See photo.ts. */
  photo: 60,
  note: 4000,
}
export type Text = keyof typeof TEXTS
export const TEXT_KEYS = Object.keys(TEXTS) as Text[]
/** Details that somebody can have more than one of. */
export const WAYS = ['phones', 'emails', 'urls', 'chats', 'related'] as const
export type WayList = (typeof WAYS)[number]
/** Everything you can know about somebody. */
export interface Details extends Record<Text, string>, Record<WayList, Way[]> {
  addresses: Address[]
  groups: string[]
}
/** What Nextcloud last said about somebody. Next time, only what changed there since then is taken over. */
export interface Card extends Details {
  id: string
}
export interface Contact extends Details {
  sources: string[]
  /** Contacts you said are somebody else, so they are not offered as a duplicate again. */
  apart: string[]
  area: string
  nc: Card[]
  /** No longer in Nextcloud. */
  left: boolean
  /** Deleted here, but still in Nextcloud. Kept, so it does not come back. */
  hidden: boolean
}
export type Contacts = Record<string, Contact>
export interface Group {
  ids: string[]
  why: string
  sure: boolean
  same: boolean
}

const s = (x: any, n = 200) =>
  String(x ?? '')
    .trim()
    .slice(0, n)
export const blank = (): Contact => ({
  ...(Object.fromEntries(TEXT_KEYS.map(k => [k, ''])) as Record<Text, string>),
  ...(Object.fromEntries(WAYS.map(k => [k, [] as Way[]])) as Record<WayList, Way[]>),
  addresses: [],
  groups: [],
  sources: [],
  apart: [],
  area: '',
  nc: [],
  left: false,
  hidden: false,
})
const LABELS: Record<string, string> = {
  cell: 'mobile',
  iphone: 'mobile',
  'work mobile': 'work',
  business: 'work',
  main: 'main',
  homepage: '',
}
export const label = (x: string) => {
  const l = s(x, 30)
    .toLowerCase()
    .replace(/^\*\s*/, '')
    .replace(/^x-/, '')
  return LABELS[l] || (['pref', 'voice', 'internet', 'text', 'msg', ''].includes(l) ? '' : l)
}

/* comparing. A number written without a country, such as 0812 or 812, is taken as Indonesian. */
const HOME = '62'
export const phoneKey = (v: string) => {
  let d = v.replace(/\D/g, '')
  if (v.trim().startsWith('+')) d = d.replace(new RegExp(`^${HOME}0`), HOME)
  else if (d.startsWith('00')) d = d.slice(2)
  else if (d.startsWith('0')) d = HOME + d.slice(1)
  else if (/^8\d{8,11}$/.test(d)) d = HOME + d
  return d.length < 7 ? '' : d // short service numbers say nothing about who it is
}
export const mailKey = (v: string) => v.trim().toLowerCase()
/** The words of a name in a fixed order, without accents or dots: "Pérez, José" and "jose perez" are the same. */
export const nameKey = (v: string) =>
  v
    .normalize('NFKD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
    .split(' ')
    .sort()
    .join(' ')
const plainKey = (v: string) => v.trim().toLowerCase()
/** An address on one line. */
export const addressText = (a: Address) =>
  [a.street, a.city, a.region, a.zip, a.country].filter(Boolean).join(', ').replace(/\n/g, ', ')
/** What makes two entries of a list the same one. */
export const KEYS: Record<WayList | 'addresses' | 'groups', (x: any) => string> = {
  phones: w => phoneKey(w.v) || w.v.replace(/\s/g, ''),
  emails: w => mailKey(w.v),
  urls: w => plainKey(w.v).replace(/\/$/, ''),
  chats: w => plainKey(w.v),
  related: w => plainKey(w.v),
  addresses: a => plainKey(addressText(a)),
  groups: plainKey,
}
export const LISTS = Object.keys(KEYS) as (keyof typeof KEYS)[]
/** Each entry once. */
const unique = <T>(l: T[], key: (x: T) => string): T[] => {
  const seen = new Map<string, any>()
  for (const w of l as any[]) {
    const old = seen.get(key(w))
    if (!old) seen.set(key(w), typeof w === 'string' ? w : { ...w })
    else if (w.label && !old.label) old.label = w.label
  }
  return [...seen.values()]
}

const many = (l: any): any[] => (Array.isArray(l) ? l : [])
/** A safe, complete contact out of anything, also out of one that an older version saved. Null when there is nothing in it. */
export const cleanContact = (c: any): Contact | null => {
  const texts = Object.fromEntries(TEXT_KEYS.map(k => [k, s(c[k], TEXTS[k])])) as Record<Text, string>
  const ways = Object.fromEntries(
    WAYS.map(k => [
      k,
      unique(
        many(c[k])
          .map(w => ({ v: s(w?.v, 400), label: label(w?.label) }))
          .filter(w => w.v)
          .slice(0, 40),
        KEYS[k],
      ),
    ]),
  ) as Record<WayList, Way[]>
  // Before version 56 there was one address, on one line.
  const addresses = (c.address ? [{ street: c.address }, ...many(c.addresses)] : many(c.addresses))
    .map((a: any): Address => ({
      label: label(a?.label),
      street: s(a?.street, 400),
      city: s(a?.city),
      region: s(a?.region),
      zip: s(a?.zip, 40),
      country: s(a?.country),
    }))
    .filter(a => addressText(a))
    .slice(0, 20)
  const list = (l: any) => [...new Set(many(l).map(x => s(x, 80)))].filter(Boolean)
  const name = texts.name || texts.org || ways.emails[0]?.v || ways.phones[0]?.v || ''
  if (!name) return null
  return {
    ...texts,
    ...ways,
    name,
    org: texts.org === name ? '' : texts.org,
    photo: /^[\w-]*$/.test(texts.photo) ? texts.photo : '',
    addresses: unique(addresses, KEYS.addresses),
    groups: unique(list(c.groups), KEYS.groups),
    sources: list(c.sources),
    apart: list(c.apart),
    area: ['personal', 'work', 'both'].includes(c.area) ? c.area : '',
    nc: many(c.nc)
      .flatMap(x => {
        const n = x?.id && cleanContact({ ...x, nc: [] })
        return n ? [cardOf(s(x.id, 300), n)] : []
      })
      .slice(0, 40),
    left: c.left === true,
    hidden: c.hidden === true,
  }
}
export const cardOf = (id: string, c: Contact): Card =>
  ({ id, ...Object.fromEntries([...TEXT_KEYS, ...LISTS].map(k => [k, c[k]])) }) as Card
/** Adds what somebody does not have yet, and changes nothing else. */
export const fillIn = (c: Contact, more: Details): Contact => {
  const n: any = { ...c }
  for (const k of TEXT_KEYS) n[k] ||= more[k]
  // The pieces of another name do not belong to this one.
  if (c.name !== more.name) for (const k of NAME_PARTS) n[k] = c[k]
  for (const k of LISTS) n[k] = [...c[k], ...more[k]]
  return cleanContact(n) || c
}
export const NAME_PARTS = ['prefix', 'first', 'middle', 'last', 'suffix'] as const
