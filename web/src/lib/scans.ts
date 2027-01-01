// A scan is what a computer's helper (or a phone) reports about itself.
import type { Edit } from './ai'
import type { Items, Row } from './model'
import { clean, hash, today, uid } from './model'
import { phoneSpec } from './phone'
import { guess } from './purpose'

export const readScan = (x: any) => {
  const j = typeof x === 'string' ? JSON.parse(x) : x
  if (j?.scan !== 1 || !j.host) throw new Error('Not a scan')
  return j
}
const all = (items: Items, t: string): Row[] =>
  Object.entries(items)
    .filter(([, v]) => v.t === t)
    .map(([id, v]) => ({ id, ...v }) as Row)
/** The gear a scan most likely belongs to, by hostname or name. */
export const guessGear = (items: Items, host: string) => {
  const h = String(host).toLowerCase()
  const a = all(items, 'asset')
  return (
    (
      a.find(x => x.host === h) ||
      a.find(x =>
        x.name
          .toLowerCase()
          .split(/[^a-z0-9-]+/)
          .includes(h),
      )
    )?.id || ''
  )
}
export const scanEdits = (items: Items, j: any, gear: string): Edit[] => {
  if (j.kind === 'phone') j = { ...j, spec: phoneSpec(j.spec, items[gear]?.spec) }
  const old: any = items[gear] || {}
  const id = items[gear] ? gear : uid()
  const seen = new Set<string>()
  const ed: Edit[] = [
    [
      id,
      clean(
        'asset',
        {
          name: old.name || j.host,
          kind: old.kind || j.kind,
          host: String(j.host).toLowerCase(),
          spec: { ...old.spec, ...j.spec },
          hw: j.hw || old.hw,
          updates: 'updates' in j ? j.updates : old.updates,
          addr: j.addr || old.addr,
          scanned: today(),
        },
        old,
      ),
    ],
  ]
  for (const k of (Array.isArray(j.keys) ? j.keys : []).slice(0, 50)) {
    const n = clean('key', {
      name: j.kind === 'phone' ? `${old.name || 'Phone'} ${String(k.name).replace(/^id_/, '')}` : k.name,
      pub: k.pub,
      asset: id,
    })
    if (!n.pub) continue
    const body = n.pub.split(' ').slice(0, 2).join(' ')
    const known = all(items, 'key')
    const note = (p: string) => p.split(' ').slice(2).join(' ')
    if (known.some(x => x.pub.startsWith(body))) continue
    // The same file with another key in it: it was renewed, so it stays one entry and its reminder starts again.
    const was = known.find(
      x =>
        x.asset === id &&
        (x.name === n.name || (!!note(n.pub) && note(x.pub) === note(n.pub))) &&
        !j.keys.some((y: any) => String(y?.pub).startsWith(x.pub.split(' ').slice(0, 2).join(' '))),
    )
    if (was) {
      const { id: key, ...rest } = was
      ed.push([key, { ...rest, pub: n.pub, made: today() } as any])
    } else ed.push(['k-' + hash(body), n])
  }
  const mine = all(items, 'service').filter(x => x.asset === id)
  for (const v of (Array.isArray(j.services) ? j.services : []).slice(0, 200)) {
    const name = String(v.name || '')
      .trim()
      .toLowerCase()
    if (!name) continue
    const was = mine.find(x => x.name.toLowerCase() === name && !seen.has(x.id))
    const sid = was?.id || 's-' + hash([id, v.kind, name, v.schedule].join('|'))
    if (seen.has(sid)) continue
    seen.add(sid)
    // Helpers up to version 16 call a scheduled task that you switched off yourself "stopped".
    ed.push([
      sid,
      clean(
        'service',
        {
          name: was?.name || v.name,
          kind: was?.kind || v.kind,
          schedule: v.schedule,
          last: v.last || '',
          state: v.kind === 'cron' && v.state === 'stopped' ? 'idle' : v.state,
          asset: id,
          auto: true,
          image: v.image || was?.image,
          ports: v.ports || was?.ports,
          what: was?.what || guess(v).what || v.about,
        },
        items[sid] || {},
      ),
    ])
  }
  for (const { id: i, ...x } of mine)
    if (x.auto && !seen.has(i) && x.state !== 'gone') ed.push([i, { ...x, state: 'gone' } as any])
  return ed
}
export const scanMessage = (j: any, ed: Edit[]) =>
  `Imported ${j.host}: specs, ${ed.filter(x => x[1]?.t === 'service' && x[1].state !== 'gone').length} services, ${ed.filter(x => x[1]?.t === 'key').length} new keys.`
