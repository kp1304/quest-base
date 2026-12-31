// Contacts: reading the files that phones and accounts export, finding duplicates, and merging them.
// Nothing here talks to the network except the two calls at the end.
import { api } from './api'

export interface Way { v: string, label: string }
export interface Contact { name: string, phones: Way[], emails: Way[], org: string, bday: string, address: string, note: string, sources: string[], apart: string[], area: string }
export type Contacts = Record<string, Contact>
export interface Group { ids: string[], why: string, sure: boolean, same: boolean }

const s = (x: any, n = 200) => String(x ?? '').trim().slice(0, n)
export const blank = (): Contact => ({ name: '', phones: [], emails: [], org: '', bday: '', address: '', note: '', sources: [], apart: [], area: '' })
const LABELS: Record<string, string> = { cell: 'mobile', iphone: 'mobile', 'work mobile': 'work', business: 'work', main: 'main' }
const label = (x: string) => { const l = s(x, 30).toLowerCase().replace(/^\*\s*/, '').replace(/^x-/, ''); return LABELS[l] || (['pref', 'voice', 'internet', 'text', 'msg', ''].includes(l) ? '' : l) }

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
export const nameKey = (v: string) => v.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim().split(' ').sort().join(' ')
const unique = (l: Way[], key: (v: string) => string) => { const seen = new Map<string, Way>(); for (const w of l) { const k = key(w.v) || w.v.replace(/\s/g, ''), old = seen.get(k); if (!old) seen.set(k, { ...w }); else if (!old.label) old.label = w.label } return [...seen.values()] }

/** A safe, complete contact out of anything. Null when there is nothing in it. */
export const cleanContact = (c: any): Contact | null => {
  const ways = (l: any): Way[] => (Array.isArray(l) ? l : []).map((w: any) => ({ v: s(w?.v), label: label(w?.label) })).filter(w => w.v).slice(0, 40), list = (l: any) => [...new Set((Array.isArray(l) ? l : []).map((x: any) => s(x, 80)).filter(Boolean))] as string[]
  const phones = unique(ways(c.phones), phoneKey), emails = unique(ways(c.emails), mailKey), org = s(c.org), name = s(c.name) || org || emails[0]?.v || phones[0]?.v || ''
  return name && (s(c.name) || org || phones.length || emails.length) ? { name, phones, emails, org: org === name ? '' : org, bday: s(c.bday, 10), address: s(c.address, 400), note: s(c.note, 4000), sources: list(c.sources), apart: list(c.apart), area: ['personal', 'work', 'both'].includes(c.area) ? c.area : '' } : null
}

/* reading a file */
/** Text from a file, whatever it was written in. */
export const decode = (b: ArrayBuffer) => {
  const u = new Uint8Array(b)
  if ((u[0] === 0xFF && u[1] === 0xFE) || (u[0] === 0xFE && u[1] === 0xFF)) return new TextDecoder(u[0] === 0xFF ? 'utf-16le' : 'utf-16be').decode(b)
  try { return new TextDecoder('utf-8', { fatal: true }).decode(b) }
  catch { return new TextDecoder('windows-1252').decode(b) }
}
const quoted = (v: string, charset: string) => {
  const bytes: number[] = []
  for (let i = 0; i < v.length; i++) { const h = v[i] === '=' && /^[0-9a-f]{2}$/i.test(v.slice(i + 1, i + 3)); if (h) { bytes.push(Number.parseInt(v.slice(i + 1, i + 3), 16)); i += 2 } else bytes.push(...new TextEncoder().encode(v[i])) }
  try { return new TextDecoder(charset || 'utf-8').decode(new Uint8Array(bytes)) } catch { return new TextDecoder().decode(new Uint8Array(bytes)) }
}
const plain = (v: string) => v.replace(/\\([nN,;:\\])/g, (_, c) => c === 'n' || c === 'N' ? '\n' : c)
const parts = (v: string) => (v.match(/(?:\\.|[^;\\])*(?:;|$)/g) || []).map(x => plain(x.replace(/;$/, '')).trim())
const birthday = (v: string, omit = '') => {
  const m = /^(\d{4}|--)-?(\d\d)-?(\d\d)/.exec(v.trim())
  return !m ? '' : `${m[1] === '--' || m[1] === (omit || '1604') ? '--' : m[1] + '-'}${m[2]}-${m[3]}`
}
export const readCards = (text: string): Contact[] => {
  const lines: string[] = []
  for (const l of text.split(/\r\n|\n|\r/)) {
    const last = lines.at(-1) || ''
    if (/^[ \t]/.test(l) && lines.length) lines[lines.length - 1] += l.slice(1)
    else if (/^[^:]*QUOTED-PRINTABLE/i.test(last) && last.endsWith('=')) lines[lines.length - 1] = last.slice(0, -1) + l
    else lines.push(l)
  }
  const out: Contact[] = []
  let c: any = null, named: Record<string, Way> = {}
  for (const l of lines) {
    if (/^BEGIN:VCARD/i.test(l)) { c = blank(); named = {}; continue }
    if (/^END:VCARD/i.test(l)) { const x = c && cleanContact(c); if (x) out.push(x); c = null; continue }
    const m = /^(?:([\w-]+)\.)?([\w-]+)((?:;(?:"[^"]*"|[^":;]|;(?=[^:]*:))*)*):(.*)$/s.exec(l)
    if (!c || !m) continue
    const [, group = '', prop, params, raw] = m, up = params.toUpperCase()
    const v = up.includes('QUOTED-PRINTABLE') ? quoted(raw, /CHARSET=([\w-]+)/.exec(up)?.[1] || '') : raw
    const kinds = params.split(';').flatMap(p => /^type=/i.test(p) ? p.slice(5).replace(/"/g, '').split(',') : /^\w+$/.test(p) ? [p] : []).map(label).filter(Boolean)
    const way = (x: string) => { const w = { v: plain(x).replace(/^(tel|mailto):/i, '').trim(), label: kinds.includes('fax') ? 'fax' : kinds[0] || '' }; if (group) named[group] = w; return w }
    switch (prop.toUpperCase()) {
      case 'FN': c.name = plain(v).trim() || c.name; break
      case 'N': { const [f = '', g = '', mid = '', pre = '', suf = ''] = parts(v); c.name ||= [pre, g, mid, f, suf].filter(Boolean).join(' '); break }
      case 'TEL': c.phones.push(way(v)); break
      case 'EMAIL': c.emails.push(way(v)); break
      case 'X-ABLABEL': if (named[group]) named[group].label = plain(v).replace(/^_\$!<(.*)>!\$_$/, '$1'); break
      case 'ORG': c.org = parts(v).filter(Boolean).join(', '); break
      case 'TITLE': if (v.trim()) c.note = [c.note, 'Job: ' + plain(v).trim()].filter(Boolean).join('\n'); break
      case 'NOTE': c.note = [c.note, plain(v).trim()].filter(Boolean).join('\n'); break
      case 'BDAY': c.bday = birthday(v, /X-APPLE-OMIT-YEAR=(\d{4})/.exec(up)?.[1]); break
      case 'ADR': c.address ||= parts(v).filter(Boolean).join(', ').replace(/\n/g, ', '); break
    }
  }
  return out
}
export const readTable = (text: string): string[][] => {
  const first = text.split('\n', 1)[0], cut = first.split(';').length > first.split(',').length ? ';' : first.split('\t').length > first.split(',').length ? '\t' : ','
  const rows: string[][] = [[]]
  let v = '', q = false
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (q) { if (c !== '"') v += c; else if (text[i + 1] === '"') { v += c; i++ } else q = false }
    else if (c === '"' && !v) q = true
    else if (c === cut || c === '\n') { rows.at(-1)!.push(v.replace(/\r$/, '')); v = ''; if (c === '\n') rows.push([]) }
    else v += c
  }
  rows.at(-1)!.push(v)
  return rows.filter(r => r.some(x => x.trim()))
}
export const readCsv = (text: string): Contact[] => {
  const [head = [], ...rows] = readTable(text.replace(/^\uFEFF/, '')), h = head.map(x => x.trim().toLowerCase())
  const find = (...names: string[]) => names.map(n => h.indexOf(n)).filter(i => i >= 0)
  const cols = (re: RegExp) => h.map((x, i) => re.test(x) ? i : -1).filter(i => i >= 0)
  const full = find('name', 'display name', 'full name', 'file as'), bits = ['title', 'name prefix', 'first name', 'given name', 'middle name', 'additional name', 'last name', 'family name', 'suffix', 'name suffix'].flatMap(n => find(n))
  const mails = cols(/^e-?mail( \d+)?( - value| address)?$/), phones = cols(/^phone( \d+)?( - value)?$|(phone|mobile|telephone)( \d+)?$/).filter(i => !/label|type/.test(h[i]))
  if (!mails.length && !phones.length) throw new Error('No phone numbers or mail addresses were found in that file.')
  const org = find('organization name', 'organization 1 - name', 'company', 'organization'), bday = find('birthday'), note = find('notes', 'note'), addr = cols(/address( \d+)? - formatted$/), jobs = find('organization title', 'organization 1 - title', 'job title')
  return rows.flatMap(r => {
    const g = (l: number[]) => l.map(i => r[i]?.trim()).find(Boolean) || ''
    const ways = (l: number[]) => l.flatMap(i => (r[i] || '').split(' ::: ').map(v => { const near = /label|type/.test(h[i - 1] || '') ? r[i - 1] : h[i].replace(/\b(phone|telephone|value|\d+)\b|-/g, ''); return { v, label: near } }))
    const x = cleanContact({ name: g(full) || bits.map(i => r[i]?.trim()).filter(Boolean).join(' '), phones: ways(phones), emails: ways(mails).map(w => ({ ...w, label: /mail|address/.test(w.label) ? '' : w.label })), org: g(org), bday: birthday(g(bday)), address: g(addr).replace(/\n/g, ', '), note: [g(jobs) && 'Job: ' + g(jobs), g(note)].filter(Boolean).join('\n') })
    return x ? [x] : []
  })
}
export const readContacts = (text: string): Contact[] => {
  const l = /BEGIN:VCARD/i.test(text) ? readCards(text) : readCsv(text)
  if (!l.length) throw new Error('There are no contacts in that file.')
  return l
}

/* duplicates */
const keysOf = (c: Contact) => [...c.phones.map(p => phoneKey(p.v)).filter(Boolean).map(k => 'p' + k), ...c.emails.map(e => 'm' + mailKey(e.v))]
/** Contacts that share a number or mail address, then those that only share a name. Somebody in the
 *  first kind is left out of the second until that one is settled. */
export const findGroups = (all: Contacts): Group[] => {
  const unite = (ids: string[], keys: (c: Contact) => string[]) => {
    const up: Record<string, string> = Object.fromEntries(ids.map(i => [i, i])), at = new Map<string, string[]>()
    const top = (i: string): string => { while (up[i] !== i) i = up[i] = up[up[i]]; return i }
    for (const i of ids) for (const k of new Set(keys(all[i]))) at.has(k) ? at.get(k)!.push(i) : at.set(k, [i])
    for (const l of at.values()) for (let a = 1; a < l.length; a++) for (let b = 0; b < a && b < 50; b++) if (!all[l[a]].apart.includes(l[b]) && !all[l[b]].apart.includes(l[a])) { up[top(l[a])] = top(l[b]); break }
    const g = new Map<string, { ids: string[], shared: Set<string> }>()
    for (const i of ids) { const t = top(i); g.has(t) ? g.get(t)!.ids.push(i) : g.set(t, { ids: [i], shared: new Set() }) }
    for (const [k, l] of at) if (l.length > 1) for (const i of l) g.get(top(i))!.shared.add(k[0])
    return [...g.values()].filter(x => x.ids.length > 1)
  }
  const ids = Object.keys(all), same = (l: string[]) => new Set(l.map(i => nameKey(all[i].name))).size === 1
  const sure = unite(ids, keysOf), taken = new Set(sure.flatMap(g => g.ids))
  const maybe = unite(ids.filter(i => !taken.has(i)), c => nameKey(c.name) ? ['n' + nameKey(c.name)] : [])
  return [...sure.map(g => ({ ids: g.ids, sure: true, same: same(g.ids), why: g.shared.has('p') ? g.shared.has('m') ? 'Same number and mail address' : 'Same number' : 'Same mail address' })), ...maybe.map(g => ({ ids: g.ids, sure: false, same: true, why: 'Same name, different details' }))]
}
/** One contact with everything from all of them. What does not fit in one box goes to the notes. */
export const merge = (list: Contact[], name = ''): Contact => {
  const best = [...list].sort((a, b) => +/\s/.test(b.name) - +/\s/.test(a.name) || b.phones.length + b.emails.length - a.phones.length - a.emails.length), main = name || best[0].name
  const all = (k: 'org' | 'bday' | 'address') => [...new Set(best.map(c => c[k]).filter(Boolean))]
  const [org, bday, address] = (['org', 'bday', 'address'] as const).map(all), names = [...new Set(list.map(c => c.name))].filter(n => nameKey(n) !== nameKey(main))
  const notes = [...new Set(best.flatMap(c => c.note ? [c.note] : []))]
  return cleanContact({ name: main, phones: best.flatMap(c => c.phones), emails: best.flatMap(c => c.emails), org: org[0], bday: bday[0], address: address[0], sources: list.flatMap(c => c.sources), apart: list.flatMap(c => c.apart), area: new Set(list.map(c => c.area)).size === 1 ? list[0].area : list.some(c => c.area === 'both') ? 'both' : list.map(c => c.area).find(Boolean) || '',
    note: [...notes, names.length && 'Also known as: ' + names.join(', '), org[1] && 'Also at: ' + org.slice(1).join('; '), bday[1] && 'Other birthday: ' + bday.slice(1).join(', '), address[1] && 'Other address: ' + address.slice(1).join('; ')].filter(Boolean).join('\n') })!
}
/** What to save when these come in. Somebody who is already here with the same details is not added again. */
export const plan = (all: Contacts, incoming: Contact[], source: string, id: () => string, area = '') => {
  const save: Contacts = {}, at = new Map<string, string[]>()
  let known = 0
  const note = (i: string, c: Contact) => at.set(nameKey(c.name), [...at.get(nameKey(c.name)) || [], i])
  for (const [i, c] of Object.entries(all)) note(i, c)
  for (const c of incoming) {
    const keys = keysOf(c), old = (at.get(nameKey(c.name)) || []).find(i => { const have = keysOf(save[i] || all[i]); return keys.every(k => have.includes(k)) && (keys.length || !have.length) })
    if (old) { known++; const o = save[old] || all[old], sources = [...new Set([...o.sources, source])]; if (sources.length !== o.sources.length) save[old] = { ...o, sources }; continue }
    const n = id(); save[n] = { ...c, sources: [source], area }; note(n, c)
  }
  return { save, known, fresh: Object.keys(save).filter(i => !all[i]).length }
}

/* writing a file that every phone can read */
export const toCards = (list: Contact[]) => {
  const e = (v: string) => v.replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/([,;])/g, '\\$1')
  const fold = (l: string) => { const out: string[] = []; let line = '', n = 0; for (const ch of l) { const w = new TextEncoder().encode(ch).length; if (n + w > 74) { out.push(line); line = ' '; n = 1 } line += ch; n += w } out.push(line); return out.join('\r\n') }
  const kind = (l: string) => { const t = ({ mobile: 'CELL', work: 'WORK', home: 'HOME', fax: 'FAX', main: 'MAIN' } as Record<string, string>)[l]; return t ? `;TYPE=${t}` : '' }
  return list.map(c => {
    const w = c.name.split(/\s+/), last = w.length > 1 ? w.pop()! : ''
    return ['BEGIN:VCARD', 'VERSION:3.0', `N:${e(last)};${e(w.join(' '))};;;`, `FN:${e(c.name)}`, c.org && `ORG:${e(c.org)}`, ...c.phones.map(p => `TEL${kind(p.label)}:${e(p.v)}`), ...c.emails.map(m => `EMAIL${kind(m.label)}:${e(m.v)}`),
      c.bday && (c.bday.startsWith('--') ? `BDAY;X-APPLE-OMIT-YEAR=1604:1604-${c.bday.slice(2)}` : `BDAY:${c.bday}`), c.address && `ADR:;;${e(c.address)};;;;`, c.note && `NOTE:${e(c.note)}`, 'END:VCARD'].filter(Boolean).map(x => fold(x as string)).join('\r\n')
  }).join('\r\n') + '\r\n'
}

/* keeping them */
export const loadContacts = async (): Promise<Contacts> => Object.fromEntries(Object.entries(await api({ op: 'contacts' })).map(([i, c]) => [i, cleanContact(c) || { ...blank(), name: 'Unnamed' }]))
/** Saves and removes together. Long lists go in several parts, saving first. */
export const sendContacts = async (save: Contacts, drop: string[], progress: (n: number) => void = () => {}) => {
  let part: Contacts = {}, size = 0, n = 0
  const send = async (d: string[] = []) => { await api({ op: 'contacts_change', save: part, drop: d }); part = {}; size = 0; progress(n) }
  for (const [i, c] of Object.entries(save)) { const l = new TextEncoder().encode(JSON.stringify(c)).length + 80; if (size + l > 200000) await send(); part[i] = c; size += l; n++ }
  await send(drop)
}
