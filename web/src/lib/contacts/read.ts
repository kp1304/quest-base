// Reading the files that phones and accounts export: vCard (.vcf) and tables (.csv).
import type { Contact, Way } from './contact'
import { blank, cleanContact, label } from './contact'

/** Text from a file, whatever it was written in. */
export const decode = (b: ArrayBuffer) => {
  const u = new Uint8Array(b)
  if ((u[0] === 0xff && u[1] === 0xfe) || (u[0] === 0xfe && u[1] === 0xff))
    return new TextDecoder(u[0] === 0xff ? 'utf-16le' : 'utf-16be').decode(b)
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(b)
  } catch {
    return new TextDecoder('windows-1252').decode(b)
  }
}
/** Undoes quoted-printable, where =C3=A9 stands for é. Old phones write names that way. */
const quoted = (v: string, charset: string) => {
  const bytes: number[] = []
  for (let i = 0; i < v.length; i++) {
    const h = v[i] === '=' && /^[0-9a-f]{2}$/i.test(v.slice(i + 1, i + 3))
    if (h) {
      bytes.push(Number.parseInt(v.slice(i + 1, i + 3), 16))
      i += 2
    } else bytes.push(...new TextEncoder().encode(v[i]))
  }
  try {
    return new TextDecoder(charset || 'utf-8').decode(new Uint8Array(bytes))
  } catch {
    return new TextDecoder().decode(new Uint8Array(bytes))
  }
}
/** Undoes the backslashes of a vCard. */
const plain = (v: string) => v.replace(/\\([nN,;:\\])/g, (_, c) => (c === 'n' || c === 'N' ? '\n' : c))
/** The pieces between the semicolons. */
const parts = (v: string) => (v.match(/(?:\\.|[^;\\])*(?:;|$)/g) || []).map(x => plain(x.replace(/;$/, '')).trim())
/** YYYY-MM-DD, or --MM-DD without a year. Apple writes 1604 when the year is not known. */
const birthday = (v: string, omit = '') => {
  const m = /^(\d{4}|--)-?(\d\d)-?(\d\d)/.exec(v.trim())
  return !m ? '' : `${m[1] === '--' || m[1] === (omit || '1604') ? '--' : m[1] + '-'}${m[2]}-${m[3]}`
}
/** The lines of a vCard file. A long line is cut in pieces there, and those are put together again. */
const unfold = (text: string) => {
  const lines: string[] = []
  for (const l of text.split(/\r\n|\n|\r/)) {
    const last = lines.at(-1) || ''
    if (/^[ \t]/.test(l) && lines.length) lines[lines.length - 1] += l.slice(1)
    else if (/^[^:]*QUOTED-PRINTABLE/i.test(last) && last.endsWith('=')) lines[lines.length - 1] = last.slice(0, -1) + l
    else lines.push(l)
  }
  return lines
}
/** Every card, with the number that stays the same when somebody changes it. */
export const readCardsById = (text: string): [string, Contact][] => {
  const out: [string, Contact][] = []
  let c: any = null
  let id = ''
  let group = false
  let named: Record<string, Way> = {} // item1.TEL and item1.X-ABLABEL belong together
  for (const l of unfold(text)) {
    if (/^BEGIN:VCARD/i.test(l)) {
      c = blank()
      id = ''
      group = false
      named = {}
      continue
    }
    if (/^END:VCARD/i.test(l)) {
      const x = c && !group && cleanContact(c)
      if (x) out.push([id, x])
      c = null
      continue
    }
    const m = /^(?:([\w-]+)\.)?([\w-]+)((?:;(?:"[^"]*"|[^":;]|;(?=[^:]*:))*)*):(.*)$/s.exec(l)
    if (!c || !m) continue
    const [, tag = '', prop, params, raw] = m
    const up = params.toUpperCase()
    const v = up.includes('QUOTED-PRINTABLE') ? quoted(raw, /CHARSET=([\w-]+)/.exec(up)?.[1] || '') : raw
    const kinds = params
      .split(';')
      .flatMap(p => (/^type=/i.test(p) ? p.slice(5).replace(/"/g, '').split(',') : /^\w+$/.test(p) ? [p] : []))
      .map(label)
      .filter(Boolean)
    const way = (x: string) => {
      const w = {
        v: plain(x)
          .replace(/^(tel|mailto):/i, '')
          .trim(),
        label: kinds.includes('fax') ? 'fax' : kinds[0] || '',
      }
      if (tag) named[tag] = w
      return w
    }
    switch (prop.toUpperCase()) {
      case 'UID':
        id = v.trim()
        break
      case 'KIND':
      case 'X-ADDRESSBOOKSERVER-KIND':
        group = v.trim().toLowerCase() === 'group'
        break // a list of people, not somebody
      case 'FN':
        c.name = plain(v).trim() || c.name
        break
      case 'N': {
        const [f = '', g = '', mid = '', pre = '', suf = ''] = parts(v)
        c.name ||= [pre, g, mid, f, suf].filter(Boolean).join(' ')
        break
      }
      case 'TEL':
        c.phones.push(way(v))
        break
      case 'EMAIL':
        c.emails.push(way(v))
        break
      case 'X-ABLABEL':
        if (named[tag]) named[tag].label = plain(v).replace(/^_\$!<(.*)>!\$_$/, '$1')
        break
      case 'ORG':
        c.org = parts(v).filter(Boolean).join(', ')
        break
      case 'TITLE':
        if (v.trim()) c.note = [c.note, 'Job: ' + plain(v).trim()].filter(Boolean).join('\n')
        break
      case 'NOTE':
        c.note = [c.note, plain(v).trim()].filter(Boolean).join('\n')
        break
      case 'BDAY':
        c.bday = birthday(v, /X-APPLE-OMIT-YEAR=(\d{4})/.exec(up)?.[1])
        break
      case 'ADR':
        c.address ||= parts(v).filter(Boolean).join(', ').replace(/\n/g, ', ')
        break
    }
  }
  return out
}
export const readCards = (text: string) => readCardsById(text).map(([, c]) => c)
/** A csv file as rows of text. Also finds out if it uses commas, semicolons or tabs. */
export const readTable = (text: string): string[][] => {
  const first = text.split('\n', 1)[0]
  const cut =
    first.split(';').length > first.split(',').length
      ? ';'
      : first.split('\t').length > first.split(',').length
        ? '\t'
        : ','
  const rows: string[][] = [[]]
  let v = ''
  let q = false
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (q) {
      if (c !== '"') v += c
      else if (text[i + 1] === '"') {
        v += c
        i++
      } else q = false
    } else if (c === '"' && !v) q = true
    else if (c === cut || c === '\n') {
      rows.at(-1)!.push(v.replace(/\r$/, ''))
      v = ''
      if (c === '\n') rows.push([])
    } else v += c
  }
  rows.at(-1)!.push(v)
  return rows.filter(r => r.some(x => x.trim()))
}
/** Google and Outlook name their columns differently, and both changed them over the years. */
export const readCsv = (text: string): Contact[] => {
  const [head = [], ...rows] = readTable(text.replace(/^\uFEFF/, ''))
  const h = head.map(x => x.trim().toLowerCase())
  const find = (...names: string[]) => names.map(n => h.indexOf(n)).filter(i => i >= 0)
  const cols = (re: RegExp) => h.map((x, i) => (re.test(x) ? i : -1)).filter(i => i >= 0)
  const full = find('name', 'display name', 'full name', 'file as')
  const bits = [
    'title',
    'name prefix',
    'first name',
    'given name',
    'middle name',
    'additional name',
    'last name',
    'family name',
    'suffix',
    'name suffix',
  ].flatMap(n => find(n))
  const mails = cols(/^e-?mail( \d+)?( - value| address)?$/)
  const phones = cols(/^phone( \d+)?( - value)?$|(phone|mobile|telephone)( \d+)?$/).filter(
    i => !/label|type/.test(h[i]),
  )
  if (!mails.length && !phones.length) throw new Error('No phone numbers or mail addresses were found in that file.')
  const org = find('organization name', 'organization 1 - name', 'company', 'organization')
  const bday = find('birthday')
  const note = find('notes', 'note')
  const addr = cols(/address( \d+)? - formatted$/)
  const jobs = find('organization title', 'organization 1 - title', 'job title')
  return rows.flatMap(r => {
    const g = (l: number[]) => l.map(i => r[i]?.trim()).find(Boolean) || ''
    const ways = (l: number[]) =>
      l.flatMap(i =>
        (r[i] || '').split(' ::: ').map(v => {
          const near = /label|type/.test(h[i - 1] || '')
            ? r[i - 1]
            : h[i].replace(/\b(phone|telephone|value|\d+)\b|-/g, '')
          return { v, label: near }
        }),
      )
    const x = cleanContact({
      name:
        g(full) ||
        bits
          .map(i => r[i]?.trim())
          .filter(Boolean)
          .join(' '),
      phones: ways(phones),
      emails: ways(mails).map(w => ({ ...w, label: /mail|address/.test(w.label) ? '' : w.label })),
      org: g(org),
      bday: birthday(g(bday)),
      address: g(addr).replace(/\n/g, ', '),
      note: [g(jobs) && 'Job: ' + g(jobs), g(note)].filter(Boolean).join('\n'),
    })
    return x ? [x] : []
  })
}
/** Either kind of file. */
export const readContacts = (text: string): Contact[] => {
  const l = /BEGIN:VCARD/i.test(text) ? readCards(text) : readCsv(text)
  if (!l.length) throw new Error('There are no contacts in that file.')
  return l
}
