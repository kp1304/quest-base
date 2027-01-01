// Reading the files that phones and accounts export: vCard (.vcf) and tables (.csv).
import type { Address, Contact } from './contact'
import { blank, cleanContact, label } from './contact'
import { hash } from '../model'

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
/** The pieces between the commas. */
const commas = (v: string) => (v.match(/(?:\\.|[^,\\])*(?:,|$)/g) || []).map(x => plain(x.replace(/,$/, '')).trim())
const GENDERS: Record<string, string> = { M: 'Male', F: 'Female', O: 'Other' }
const onePlace = (l: string[]) => l.filter(Boolean).join(', ').replace(/\n/g, ', ')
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
/** Every card, with the number that stays the same when somebody changes it. Pictures in the text go in `pictures`. */
export const readCardsById = (text: string, pictures?: Map<string, string>): [string, Contact][] => {
  const out: [string, Contact][] = []
  let c: any = null
  let id = ''
  let group = false
  let named: Record<string, { label: string }> = {} // item1.TEL and item1.X-ABLABEL belong together
  let dates: { v: string; label: string }[] = []
  let members: string[] = []
  const groups: [string, string[]][] = [] // an iPhone keeps a group as a card with the numbers of its people
  for (const l of unfold(text)) {
    if (/^BEGIN:VCARD/i.test(l)) {
      c = blank()
      id = ''
      group = false
      named = {}
      dates = []
      members = []
      continue
    }
    if (/^END:VCARD/i.test(l)) {
      if (c && group && c.name) groups.push([c.name, members])
      if (c) c.anniversary ||= dates.find(d => /anniversary/i.test(d.label))?.v || ''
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
      const service = /X-SERVICE-TYPE="?([^;:"]+)/i.exec(params)?.[1]
      const w = {
        v: plain(x)
          .replace(/^(tel|mailto):/i, '')
          .trim(),
        label: service || (kinds.includes('fax') ? 'fax' : kinds[0] || ''),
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
      case 'MEMBER':
      case 'X-ADDRESSBOOKSERVER-MEMBER':
        members.push(v.trim())
        break
      case 'FN':
        c.name = plain(v).trim() || c.name
        break
      case 'N': {
        const [f = '', g = '', mid = '', pre = '', suf = ''] = parts(v)
        Object.assign(c, { prefix: pre, first: g, middle: mid, last: f, suffix: suf })
        c.name ||= [pre, g, mid, f, suf].filter(Boolean).join(' ')
        break
      }
      case 'TEL':
        c.phones.push(way(v))
        break
      case 'EMAIL':
        c.emails.push(way(v))
        break
      case 'URL':
        c.urls.push(way(v))
        break
      case 'IMPP':
      case 'X-SOCIALPROFILE':
        c.chats.push(way(v))
        break
      case 'RELATED':
      case 'X-ABRELATEDNAMES':
        if (!/^urn:/i.test(v)) c.related.push(way(v))
        break
      case 'X-MANAGERSNAME':
        if (v.trim()) c.related.push({ v: plain(v), label: 'manager' })
        break
      case 'X-ABLABEL':
        if (named[tag]) named[tag].label = plain(v).replace(/^_\$!<(.*)>!\$_$/, '$1')
        break
      case 'ORG':
        c.org = parts(v)[0] || ''
        c.dept = parts(v).slice(1).filter(Boolean).join(', ')
        break
      case 'TITLE':
        c.title = plain(v)
        break
      case 'ROLE':
        c.role = plain(v)
        break
      case 'NICKNAME':
        c.nick = commas(v).filter(Boolean).join(', ')
        break
      case 'CATEGORIES':
        c.groups.push(...commas(v))
        break
      case 'GENDER':
        c.gender = GENDERS[v.trim()[0]?.toUpperCase()] || ''
        break
      case 'LANG':
        c.lang = [c.lang, plain(v).trim()].filter(Boolean).join(', ')
        break
      case 'TZ':
        c.zone = plain(v)
        break
      case 'PHOTO': {
        const data = raw.replace(/^data:[^,]*,/i, '').replace(/\s/g, '')
        if (pictures && !/^(https?|uri):/i.test(data) && data.length > 100) {
          c.photo = `f${hash(data)}-${data.length.toString(36)}`
          pictures.set(c.photo, data)
        }
        break
      }
      case 'X-QUEST-PHOTO': // what our own server puts in the place of a picture
        c.photo = v.trim()
        break
      case 'ANNIVERSARY':
      case 'X-ANNIVERSARY':
        c.anniversary = birthday(v)
        break
      case 'X-ABDATE': {
        const d = { v: birthday(v), label: '' }
        if (tag) named[tag] = d
        dates.push(d)
        break
      }
      case 'NOTE':
        c.note = [c.note, plain(v).trim()].filter(Boolean).join('\n')
        break
      case 'BDAY':
        c.bday = birthday(v, /X-APPLE-OMIT-YEAR=(\d{4})/.exec(up)?.[1])
        break
      case 'ADR': {
        const [box = '', extra = '', street = '', city = '', region = '', zip = '', country = ''] = parts(v)
        const a = { label: kinds[0] || '', street: onePlace([box, extra, street]), city, region, zip, country }
        if (tag) named[tag] = a
        c.addresses.push(a)
        break
      }
    }
  }
  const at = new Map(out)
  for (const [name, ids] of groups)
    for (const i of ids) {
      const p = at.get(i) || at.get(i.replace(/^urn:uuid:/i, ''))
      if (p && !p.groups.includes(name)) p.groups.push(name)
    }
  return out
}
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
  // Google: "address 1 - city". Outlook: "home city".
  const places = [
    ...new Set(h.flatMap(x => /^(address \d+ - |home |business |other )(?=street|city)/.exec(x)?.[1] || [])),
  ]
  const labels = find('labels', 'group membership', 'categories')
  const sites = cols(/^(web ?site( \d+)? - value|web page|personal web page)$/)
  const nick = find('nickname')
  const dept = find('organization department', 'organization 1 - department', 'department')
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
      first: g(find('first name', 'given name')),
      middle: g(find('middle name', 'additional name')),
      last: g(find('last name', 'family name')),
      nick: g(nick),
      dept: g(dept),
      title: g(jobs),
      bday: birthday(g(bday)),
      addresses: places.map((p): Address => {
        const a = (...names: string[]) => g(find(...names.map(n => p + n)))
        return {
          label: p.startsWith('address') ? a('label', 'type') : p.trim(),
          street: onePlace([a('po box'), a('extended address'), a('street')]),
          city: a('city'),
          region: a('region', 'state'),
          zip: a('postal code'),
          country: a('country', 'country/region'),
        }
      }),
      urls: sites.flatMap(i => (r[i] || '').split(' ::: ').map(v => ({ v, label: '' }))),
      groups: g(labels)
        .split(/ ::: |;/)
        .filter(x => !x.trim().startsWith('*')), // Google's own, such as * myContacts
      note: g(note),
    })
    return x ? [x] : []
  })
}
/** Either kind of file. */
export const readContacts = (text: string, pictures?: Map<string, string>): Contact[] => {
  const l = /BEGIN:VCARD/i.test(text) ? readCardsById(text, pictures).map(([, c]) => c) : readCsv(text)
  if (!l.length) throw new Error('There are no contacts in that file.')
  return l
}
