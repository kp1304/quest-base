// Writing a vCard file that every phone can read.
import type { Contact } from './contact'

/** `photos` has the pictures themselves, by their number. */
export const toCards = (list: Contact[], photos = new Map<string, string>()) => {
  const e = (v: string) =>
    v
      .replace(/\\/g, '\\\\')
      .replace(/\n/g, '\\n')
      .replace(/([,;])/g, '\\$1')
  // A line may be 75 bytes at most; the rest goes on the next line, after a space.
  const fold = (l: string) => {
    const out: string[] = []
    let line = ''
    let n = 0
    for (const ch of l) {
      const w = new TextEncoder().encode(ch).length
      if (n + w > 74) {
        out.push(line)
        line = ' '
        n = 1
      }
      line += ch
      n += w
    }
    out.push(line)
    return out.join('\r\n')
  }
  const kind = (l: string) => {
    const t = ({ mobile: 'CELL', work: 'WORK', home: 'HOME', fax: 'FAX', main: 'MAIN' } as Record<string, string>)[l]
    return t ? `;TYPE=${t}` : ''
  }
  return (
    list
      .map(c => {
        const w = c.name.split(/\s+/)
        const last = w.length > 1 ? w.pop()! : ''
        const n = c.first || c.last ? [c.last, c.first, c.middle, c.prefix, c.suffix] : [last, w.join(' '), '', '', '']
        // A kind that vCard does not know goes on a line of its own: item1.TEL and item1.X-ABLABEL.
        let items = 0
        const line = (prop: string, l: string, v: string) =>
          !l || kind(l) ? [`${prop}${kind(l)}:${v}`] : [`item${++items}.${prop}:${v}`, `item${items}.X-ABLABEL:${e(l)}`]
        const day = (prop: string, v: string) =>
          v && (v.startsWith('--') ? `${prop};X-APPLE-OMIT-YEAR=1604:1604-${v.slice(2)}` : `${prop}:${v}`)
        const photo = photos.get(c.photo)
        return [
          'BEGIN:VCARD',
          'VERSION:3.0',
          `N:${n.map(e).join(';')}`,
          `FN:${e(c.name)}`,
          c.nick && `NICKNAME:${e(c.nick)}`,
          (c.org || c.dept) && `ORG:${e(c.org)}${c.dept && ';' + e(c.dept)}`,
          c.title && `TITLE:${e(c.title)}`,
          c.role && `ROLE:${e(c.role)}`,
          ...c.phones.flatMap(p => line('TEL', p.label, e(p.v))),
          ...c.emails.flatMap(m => line('EMAIL', m.label, e(m.v))),
          ...c.addresses.flatMap(a =>
            line('ADR', a.label, `;;${[a.street, a.city, a.region, a.zip, a.country].map(e).join(';')}`),
          ),
          ...c.urls.flatMap(u => line('URL', u.label, e(u.v))),
          ...c.chats.map(x =>
            /^https?:/i.test(x.v)
              ? `X-SOCIALPROFILE${x.label && `;TYPE="${x.label.replace(/"/g, '')}"`}:${e(x.v)}`
              : `IMPP${x.label && `;X-SERVICE-TYPE="${x.label.replace(/"/g, '')}"`}:${e(x.v)}`,
          ),
          ...c.related.flatMap(x => line('X-ABRELATEDNAMES', x.label, e(x.v))),
          c.groups.length && `CATEGORIES:${c.groups.map(e).join(',')}`,
          day('BDAY', c.bday),
          day('X-ANNIVERSARY', c.anniversary),
          c.gender && `GENDER:${c.gender[0]}`,
          c.lang && `LANG:${e(c.lang)}`,
          c.zone && `TZ:${e(c.zone)}`,
          photo && `PHOTO;ENCODING=b;TYPE=JPEG:${photo}`,
          c.note && `NOTE:${e(c.note)}`,
          'END:VCARD',
        ]
          .filter(Boolean)
          .map(x => fold(x as string))
          .join('\r\n')
      })
      .join('\r\n') + '\r\n'
  )
}
