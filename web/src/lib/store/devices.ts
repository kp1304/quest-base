// Connected computers and phones, and the scans they send.
import type { Edit } from '../ai'
import { toast } from 'vue-sonner'
import { api } from '../api'
import { readScan, scanEdits } from '../scans'
import { openDialog } from '../ui'
import { app } from './app'
import { gear, rows } from './items'
import { change, write } from './save'
import { fail, say } from './say'
import { sync } from './sync'

export const rescan = (host: string) =>
  api({ op: 'scan', host }).then(() => say(`Asked ${host} to look again. It takes a minute.`), fail)
export const phoneOf = (v?: any) => (v?.host ? app.phones.find(p => p.host === v.host) : undefined)
/** A new key for one phone in Gear. Its scans go to that phone, so it is never added twice. */
export const connectPhone = async (id: string, termux = false) => {
  const v = app.items[id]
  const j = await api({ op: 'phone_key', host: v.host, termux })
  if (v.host !== j.host) change([[id, { ...v, host: j.host }]])
  app.phones = [...app.phones.filter(x => x.host !== j.host), { host: j.host, seen: 0, termux: +termux, asked: 0 }]
  return j
}
export const disconnectPhone = async (host: string) => {
  await api({ op: 'phone_off', host })
  app.phones = app.phones.filter(x => x.host !== host)
  say('That phone can no longer send updates.')
}
export const scanPhone = async (v: any) => {
  await api({ op: 'phone_scan', host: v.host })
  say(
    `Asked for a new scan. It arrives within a minute while Termux is open on ${v.name}. Otherwise, open Termux there.`,
  )
  sync().catch(() => {})
}

/** Known machines update on their own. A new one waits until somebody says which gear it is. */
const known = new Set<string>()
export const inbox = () => {
  for (const x of rows('scan')) {
    try {
      const j = readScan(x.data)
      const a = gear.value.find(v => v.host === String(j.host).toLowerCase())
      if (a) {
        for (const [i, v] of [...scanEdits(app.items, j, a.id), [x.id, null] as Edit]) write(i, v)
        say(`Updated ${a.name} from its latest scan.`)
      } else if (!known.has(x.id)) {
        known.add(x.id)
        toast(`New scan from ${j.host}.`, {
          duration: 20000,
          action: { label: 'Choose gear', onClick: () => openDialog('scan', x.id) },
        })
      }
    } catch {
      write(x.id, null)
    }
  }
}
