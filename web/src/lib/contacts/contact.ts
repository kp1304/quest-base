// What a contact looks like, and how two of them are compared.
/** A way to reach somebody: a number or an address, and what it is for. */
export interface Way {
  v: string
  label: string
}
export interface Contact {
  name: string
  phones: Way[]
  emails: Way[]
  org: string
  bday: string
  address: string
  note: string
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
/** What Nextcloud last said about somebody. Next time, only what changed there since then is taken over. */
export interface Card {
  id: string
  name: string
  phones: Way[]
  emails: Way[]
  org: string
  bday: string
  address: string
  note: string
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
  name: '',
  phones: [],
  emails: [],
  org: '',
  bday: '',
  address: '',
  note: '',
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
export const wayKey = (v: string, key: (v: string) => string) => key(v) || v.replace(/\s/g, '')
/** Each number or address once. */
const unique = (l: Way[], key: (v: string) => string) => {
  const seen = new Map<string, Way>()
  for (const w of l) {
    const k = wayKey(w.v, key)
    const old = seen.get(k)
    if (!old) seen.set(k, { ...w })
    else if (!old.label) old.label = w.label
  }
  return [...seen.values()]
}

/** A safe, complete contact out of anything. Null when there is nothing in it. */
export const cleanContact = (c: any): Contact | null => {
  const ways = (l: any): Way[] =>
    (Array.isArray(l) ? l : [])
      .map((w: any) => ({ v: s(w?.v), label: label(w?.label) }))
      .filter(w => w.v)
      .slice(0, 40)
  const list = (l: any) =>
    [...new Set((Array.isArray(l) ? l : []).map((x: any) => s(x, 80)).filter(Boolean))] as string[]
  const phones = unique(ways(c.phones), phoneKey)
  const emails = unique(ways(c.emails), mailKey)
  const org = s(c.org)
  const name = s(c.name) || org || emails[0]?.v || phones[0]?.v || ''
  return name && (s(c.name) || org || phones.length || emails.length)
    ? {
        name,
        phones,
        emails,
        org: org === name ? '' : org,
        bday: s(c.bday, 10),
        address: s(c.address, 400),
        note: s(c.note, 4000),
        sources: list(c.sources),
        apart: list(c.apart),
        area: ['personal', 'work', 'both'].includes(c.area) ? c.area : '',
        nc: (Array.isArray(c.nc) ? c.nc : [])
          .flatMap((x: any) => {
            const n = x?.id && cleanContact({ ...x, nc: [] })
            return n ? [cardOf(s(x.id, 300), n)] : []
          })
          .slice(0, 40),
        left: c.left === true,
        hidden: c.hidden === true,
      }
    : null
}
export const cardOf = (id: string, { name, phones, emails, org, bday, address, note }: Contact): Card => ({
  id,
  name,
  phones,
  emails,
  org,
  bday,
  address,
  note,
})
