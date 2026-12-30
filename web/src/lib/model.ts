// What an item looks like, and the rules for changing one. No page or network code here.
export type ItemType = 'asset' | 'upkeep' | 'quest' | 'service' | 'key'
export interface Item { t: string, [key: string]: any }
export interface Row extends Item { id: string }
export type Items = Record<string, Item>

export const TYPES: ItemType[] = ['asset', 'upkeep', 'quest', 'service', 'key']
export const TYPE_NAME: Record<string, string> = { asset: 'gear', upkeep: 'reminder', quest: 'quest', service: 'service', key: 'SSH key' }
export const KINDS = ['laptop', 'desktop', 'server', 'storage', 'network', 'domain', 'license', 'phone', 'screen', 'other']
export const SERVICE_KINDS = ['website', 'container', 'cron', 'game', 'system']
export const LINES: Record<string, string> = { main: 'Main quest', side: 'Side quest', hobby: 'Hobby quest', daily: 'Daily quest' }
export const SPEC: Record<string, string> = { model: 'Model', cpu: 'Processor', ram: 'Memory', gpu: 'Graphics', disk: 'Storage', screen: 'Screen', os: 'System' }
export const STATES: Record<string, string> = { running: 'Running', stopped: 'Stopped', gone: 'Gone' }
export const PUB = /^(ssh-(?:ed25519|rsa|dss)|ecdsa-sha2-nistp\d+|sk-[\w@.-]+)\s+([A-Za-z0-9+/=]{40,})(?:\s+(.*))?$/

export const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)
export const uid = () => 'i' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7)
export const hash = (t: string) => {
  let a = 2166136261, b = 5381
  for (const c of t) { a = Math.imul(a ^ c.charCodeAt(0), 16777619); b = Math.imul(b, 33) ^ c.charCodeAt(0) }
  return (a >>> 0).toString(36) + (b >>> 0).toString(36)
}

/* dates are plain YYYY-MM-DD text */
export const today = () => {
  const d = new Date()
  return [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-')
}
export const isDate = (s: any) => /^\d{4}-\d\d-\d\d$/.test(s || '') && !Number.isNaN(Date.parse(s))
export const days = (d: string) => Math.round((Date.parse(d) - Date.parse(today())) / 864e5)
export const addMonths = (d: string, m: number) => {
  const [y, mo, da] = d.split('-').map(Number), last = new Date(Date.UTC(y, mo - 1 + m + 1, 0)).getUTCDate()
  return new Date(Date.UTC(y, mo - 1 + m, Math.min(da, last))).toISOString().slice(0, 10)
}
export const longDate = (d: string) => new Date(d + 'T00:00').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
export const clock = (unix: number) => new Date(unix * 1000).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' })
export const when = (d: string) => {
  if (!d) return 'Set a date'
  const n = days(d)
  return n < 0 ? `${-n} day${n === -1 ? '' : 's'} late` : n === 0 ? 'Today' : n === 1 ? 'Tomorrow' : n < 60 ? `In ${n} days` : longDate(d)
}
export const repeats = (every: number) => !every ? '' : ({ 1: 'monthly', 12: 'yearly' } as any)[every] || `every ${every} months`

export type Lamp = 'late' | 'soon' | 'ask' | 'ok'
export const stateOf = (x: Item): Lamp => !x.due ? 'ask' : days(x.due) < 0 ? 'late' : days(x.due) <= 30 ? 'soon' : 'ok'
export const isDone = (q: Item) => !!q.done && (q.line !== 'daily' || q.done === today())
export const isAuto = (host?: string) => /^phone-[0-9a-f]{8}$/.test(host || '')

const cleanHw = (h: any) => {
  if (!h || typeof h !== 'object' || Array.isArray(h)) return null
  const s = (x: any, n = 120) => String(x ?? '').trim().slice(0, n), n = (x: any) => Math.max(0, +x || 0)
  const l = (x: any, f: (y: any) => any) => (Array.isArray(x) ? x : []).slice(0, 32).map(f)
  return {
    board: { maker: s(h.board?.maker), model: s(h.board?.model), bios: s(h.board?.bios) },
    cpu: { name: s(h.cpu?.name), cores: n(h.cpu?.cores), threads: n(h.cpu?.threads), socket: s(h.cpu?.socket) },
    ram: { slots: Math.min(64, n(h.ram?.slots)), max: n(h.ram?.max), sticks: l(h.ram?.sticks, x => ({ slot: s(x?.slot), gb: n(x?.gb), type: s(x?.type, 20), mhz: n(x?.mhz), maker: s(x?.maker), part: s(x?.part) })) },
    gpus: l(h.gpus, x => ({ name: s(x?.name, 200), gb: n(x?.gb), virtual: !!x?.virtual })),
    disks: l(h.disks, x => ({ name: s(x?.name), gb: n(x?.gb), type: s(x?.type, 30) })),
    screens: l(h.screens, x => ({ name: s(x?.name, 60), w: n(x?.w), h: n(x?.h), inch: n(x?.inch), own: !!x?.own })),
    battery: h.battery && n(h.battery.health) ? { health: Math.min(100, n(h.battery.health)), cycles: n(h.battery.cycles) } : null,
    vols: l(h.vols, x => ({ name: s(x?.name), gb: n(x?.gb), free: n(x?.free) })),
  }
}

/** Makes a safe, complete item out of anything: a form, the AI, a scan or a backup. */
export const clean = (t: string, v: any, old: any = {}): Item => {
  const s = (x: any, n = 160) => String(x ?? '').trim().slice(0, n), date = (x: any) => isDate(x) ? x : ''
  const pick = (x: any, l: string[], d: string) => l.includes(x) ? x : d
  const o = { ...old, ...v }, b = { t, name: s(o.name) || 'Untitled', note: s(o.note, 600) }
  if (t === 'asset')
    return { ...b, kind: pick(o.kind, KINDS, 'other'), where: s(o.where), bought: date(o.bought), host: s(o.host, 80).toLowerCase(), spec: Object.fromEntries(Object.keys(SPEC).map(k => [k, s(o.spec?.[k], 300)]).filter(x => x[1])), scanned: date(o.scanned), hw: cleanHw(o.hw) }
  if (t === 'service')
    return { ...b, kind: pick(o.kind, SERVICE_KINDS, 'system'), asset: s(o.asset), url: /^https?:\/\//.test(o.url || '') ? s(o.url, 300) : '', schedule: s(o.schedule, 80), state: pick(o.state, Object.keys(STATES), ''), auto: !!o.auto }
  if (t === 'key') {
    const m = PUB.exec(s(o.pub, 4000))
    return { ...b, asset: s(o.asset), pub: m ? [m[1], m[2], (m[3] || '').replace(/[^\w@.\-+:, ]/g, '')].join(' ').trim() : '' }
  }
  if (t === 'upkeep')
    return { ...b, kind: pick(o.kind, ['renewal', 'maintenance'], 'maintenance'), asset: s(o.asset), due: date(o.due), every: Math.max(0, Math.min(120, Math.round(+o.every) || 0)), times: Math.max(0, +old.times || +o.times || 0), closed: date(o.closed) }
  return { ...b, t: 'quest', line: pick(o.line, Object.keys(LINES), o.size === 'boss' ? 'main' : o.side === 'hobby' ? 'hobby' : 'side'), due: date(o.due), done: date(o.done), steps: (Array.isArray(o.steps) ? o.steps : []).slice(0, 30).map((x: any) => typeof x === 'string' ? { n: s(x), d: false } : { n: s(x?.n), d: !!x?.d }).filter((x: any) => x.n) }
}

/** The item after somebody finishes it. Repeating reminders move on to their next date. */
export const finish = (v: Item): Item => v.t === 'quest'
  ? { ...v, done: today(), steps: v.line === 'daily' ? v.steps.map((s: any) => ({ ...s, d: false })) : v.steps }
  : v.every
    ? { ...v, due: addMonths(v.kind === 'renewal' && v.due ? v.due : today(), v.every), times: (v.times || 0) + 1 }
    : { ...v, closed: today(), times: (v.times || 0) + 1 }
