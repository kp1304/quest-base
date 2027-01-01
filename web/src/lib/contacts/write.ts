// Writing a vCard file that every phone can read.
import type { Contact } from './contact'

export const toCards = (list: Contact[]) => {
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
        return [
          'BEGIN:VCARD',
          'VERSION:3.0',
          `N:${e(last)};${e(w.join(' '))};;;`,
          `FN:${e(c.name)}`,
          c.org && `ORG:${e(c.org)}`,
          ...c.phones.map(p => `TEL${kind(p.label)}:${e(p.v)}`),
          ...c.emails.map(m => `EMAIL${kind(m.label)}:${e(m.v)}`),
          c.bday &&
            (c.bday.startsWith('--') ? `BDAY;X-APPLE-OMIT-YEAR=1604:1604-${c.bday.slice(2)}` : `BDAY:${c.bday}`),
          c.address && `ADR:;;${e(c.address)};;;;`,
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
