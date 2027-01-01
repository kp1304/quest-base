// The kinds of items and the words for them. Everything you keep is an Item: `t` says what it is (gear, a
// quest, a key, ...) and the other fields depend on that. clean.ts has the full list of fields for each.
import { today } from './dates'

export type ItemType = 'asset' | 'upkeep' | 'quest' | 'service' | 'key' | 'place' | 'app'
export interface Item {
  t: string
  [key: string]: any
}
/** An item together with its id, for lists. */
export interface Row extends Item {
  id: string
}
export type Items = Record<string, Item>

export const TYPES: ItemType[] = ['asset', 'upkeep', 'quest', 'service', 'key', 'place', 'app']
export const TYPE_NAME: Record<string, string> = {
  asset: 'gear',
  upkeep: 'reminder',
  quest: 'quest',
  service: 'service',
  key: 'SSH key',
  place: 'place',
  app: 'app',
}
export const KINDS = [
  'laptop',
  'desktop',
  'server',
  'storage',
  'network',
  'domain',
  'license',
  'phone',
  'tablet',
  'watch',
  'screen',
  'television',
  'console',
  'printer',
  'other',
]
export const SERVICE_KINDS = ['website', 'container', 'cron', 'game', 'system']
export const LINES: Record<string, string> = {
  main: 'Main quest',
  side: 'Side quest',
  hobby: 'Hobby quest',
  daily: 'Daily quest',
}
export const SPEC: Record<string, string> = {
  model: 'Model',
  cpu: 'Processor',
  ram: 'Memory',
  gpu: 'Graphics',
  disk: 'Storage',
  screen: 'Screen',
  os: 'System',
}
export const STATES: Record<string, string> = {
  running: 'Running',
  stopped: 'Stopped',
  failed: 'Failed',
  idle: 'Not running',
  gone: 'Gone',
}
/** A public SSH key: type, key, and the note behind it. */
export const PUB = /^(ssh-(?:ed25519|rsa|dss)|ecdsa-sha2-nistp\d+|sk-[\w@.-]+)\s+([A-Za-z0-9+/=]{40,})(?:\s+(.*))?$/

/** A daily quest is open again every day. */
export const isDone = (q: Item) => !!q.done && (q.line !== 'daily' || q.done === today())
/** A phone that reports by itself gets such a name. */
export const isAuto = (host?: string) => /^phone-[0-9a-f]{8}$/.test(host || '')

/* Personal or work. An item without its own answer follows the machine it belongs to. */
export const AREAS: Record<string, string> = { personal: 'Personal', work: 'Work', both: 'Both' }
export const SIDED = ['asset', 'upkeep', 'quest', 'service', 'key']
export const areaOf = (v: Item | undefined, items: Items): string =>
  !v ? '' : v.area || (v.asset && items[v.asset]?.area) || ''

export const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)
/** A new id. */
export const uid = () => 'i' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7)
/** A short fixed code for a text, so the same key or service always gets the same id. Not for secrets. */
export const hash = (t: string) => {
  let a = 2166136261
  let b = 5381
  for (const c of t) {
    a = Math.imul(a ^ c.charCodeAt(0), 16777619)
    b = Math.imul(b, 33) ^ c.charCodeAt(0)
  }
  return (a >>> 0).toString(36) + (b >>> 0).toString(36)
}

/** All items of one type, with their ids. */
export const rowsOf = (items: Items, type: string): Row[] =>
  Object.entries(items)
    .filter(([, v]) => v.t === type)
    .map(([id, v]) => ({ id, ...v }) as Row)
/** Phones and tablets report about themselves in the same way. */
export const isMobile = (v: any) => ['phone', 'tablet'].includes(v?.kind)
