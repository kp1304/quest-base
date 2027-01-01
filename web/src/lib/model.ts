// What an item looks like, and the rules for changing one. No page or network code here.
export type ItemType = 'asset' | 'upkeep' | 'quest' | 'service' | 'key' | 'place' | 'app'
export interface Item {
  t: string
  [key: string]: any
}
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
  'screen',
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
export const PUB = /^(ssh-(?:ed25519|rsa|dss)|ecdsa-sha2-nistp\d+|sk-[\w@.-]+)\s+([A-Za-z0-9+/=]{40,})(?:\s+(.*))?$/

const SSH = /^[a-z_][\w.-]{0,31}@[a-z0-9](?:[a-z0-9.-]{0,200}[a-z0-9])?(?::\d{1,5})?$/i

export const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)
export const uid = () => 'i' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7)
export const hash = (t: string) => {
  let a = 2166136261
  let b = 5381
  for (const c of t) {
    a = Math.imul(a ^ c.charCodeAt(0), 16777619)
    b = Math.imul(b, 33) ^ c.charCodeAt(0)
  }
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
  const [y, mo, da] = d.split('-').map(Number)
  const last = new Date(Date.UTC(y, mo - 1 + m + 1, 0)).getUTCDate()
  return new Date(Date.UTC(y, mo - 1 + m, Math.min(da, last))).toISOString().slice(0, 10)
}
/** Reads 2027-03-14, 2027/3/14 or 20270314. Anything else gives an empty text. */
export const readDate = (s: any) => {
  const m = /^\s*(\d{4})[-/. ]?(\d{1,2})[-/. ]?(\d{1,2})\s*$/.exec(s || '')
  const d = m ? `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}` : ''
  return isDate(d) && new Date(d).toISOString().startsWith(d) ? d : ''
}
const stamp = (d: Date) =>
  [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-')
export const dayOf = (unix: number) => stamp(new Date(unix * 1000))
export const clock = (unix: number) => dayOf(unix) + ' ' + new Date(unix * 1000).toTimeString().slice(0, 5)
export const when = (d: string) => {
  if (!d) return 'Set a date'
  const n = days(d)
  return n < 0
    ? `${-n} day${n === -1 ? '' : 's'} late`
    : n === 0
      ? 'Today'
      : n === 1
        ? 'Tomorrow'
        : n < 60
          ? `In ${n} days`
          : d
}
export const repeats = (every: number) =>
  !every ? '' : ({ 1: 'monthly', 12: 'yearly' } as any)[every] || `every ${every} months`

export type Lamp = 'late' | 'soon' | 'ask' | 'ok'

/* Licences, domains and rented servers are things you own for a while, not tasks. */
export const TERMS: Record<string, string> = {
  manual: 'I renew it myself',
  auto: 'Renews by itself',
  ends: 'Ends on a date',
  perpetual: 'Perpetual, never ends',
}
export const isTermed = (v: Item) => v.t === 'asset' && (['domain', 'license'].includes(v.kind) || !!v.term)
/** The date it runs until. One that renews by itself moves on without anybody touching it. */
export const endOf = (v: Item): string => {
  if (v.term === 'perpetual' || !v.expires) return ''
  let d = v.expires
  if (v.term === 'auto' && v.every) for (let n = 1; days(d) < 0 && n < 1200; n++) d = addMonths(v.expires, v.every * n)
  return d
}
export const endText = (v: Item) => {
  const d = endOf(v)
  const n = d ? days(d) : 0
  return !d || n > 60
    ? ''
    : n < 0
      ? `ended ${-n} day${n === -1 ? '' : 's'} ago`
      : `${v.term === 'auto' ? 'renews' : 'ends'} ${when(d).toLowerCase()}`
}
/** When an SSH key should be looked at again. */
export const keyDue = (v: Item): string => (v.made && v.every ? addMonths(v.made, v.every) : '')
/** The one date that matters for any item: due, runs until, or replace by. */
export const dateOf = (v: Item): string => (v.t === 'asset' ? endOf(v) : v.t === 'key' ? keyDue(v) : v.due || '')
export const stateOf = (x: Item): Lamp => {
  if (x.t === 'key' && !x.every) return 'ok' // no reminder wanted
  if (x.t === 'asset' && (!isTermed(x) || x.term === 'perpetual')) return 'ok'
  const d = dateOf(x)
  if (x.term === 'ends' && d && days(d) < -30) return 'ok' // over and done with
  return !d ? 'ask' : days(d) < 0 ? 'late' : days(d) <= 30 ? 'soon' : 'ok'
}
/* Something that runs out is pointed out four times: a month, a week, five days and a day before.
   That goes for licences, domains and rented servers, and for a warranty or other renewal reminder.
   Perpetual things never are, and what renews by itself only needs a look, so it stays in the list. */
export const NUDGES: [number, string][] = [
  [1, '1 day'],
  [5, '5 days'],
  [7, '1 week'],
  [30, '1 month'],
]
export const NUDGE_TEXT = [...NUDGES]
  .reverse()
  .map(n => n[1])
  .join(', ')
  .replace(/, (?=[^,]*$)/, ' and ')
const nudged = (v: Item) =>
  v.t === 'upkeep' ? v.kind === 'renewal' && !v.closed : isTermed(v) && !['auto', 'perpetual'].includes(v.term)
/** The reminder that counts now, or nothing. Putting it off lasts until the next one. */
export const nudgeOf = (v: Item): { key: string; left: number } | null => {
  if (!nudged(v)) return null
  const d = dateOf(v)
  const left = d ? days(d) : 99
  const step = left < 0 ? 0 : NUDGES.find(n => left <= n[0])?.[0]
  const key = `${d}:${step}`
  return !d || step === undefined || left < -30 || v.later === key ? null : { key, left }
}
/** The dates it will be pointed out on. */
export const nudgeDates = (v: Item): string[] =>
  !nudged(v) || !dateOf(v)
    ? []
    : [...NUDGES].reverse().map(n => stamp(new Date(new Date(dateOf(v) + 'T12:00').getTime() - n[0] * 864e5)))

export const isDone = (q: Item) => !!q.done && (q.line !== 'daily' || q.done === today())
export const isAuto = (host?: string) => /^phone-[0-9a-f]{8}$/.test(host || '')

/* Personal or work. An item without its own answer follows the machine it belongs to. */
export const AREAS: Record<string, string> = { personal: 'Personal', work: 'Work', both: 'Both' }
export const SIDED = ['asset', 'upkeep', 'quest', 'service', 'key']
export const areaOf = (v: Item | undefined, items: Items): string =>
  !v ? '' : v.area || (v.asset && items[v.asset]?.area) || ''

const cleanHw = (h: any) => {
  if (!h || typeof h !== 'object' || Array.isArray(h)) return null
  const s = (x: any, n = 120) =>
    String(x ?? '')
      .trim()
      .slice(0, n)
  const n = (x: any) => Math.max(0, +x || 0)
  const l = (x: any, f: (y: any) => any) => (Array.isArray(x) ? x : []).slice(0, 32).map(f)
  return {
    board: { maker: s(h.board?.maker), model: s(h.board?.model), bios: s(h.board?.bios) },
    cpu: { name: s(h.cpu?.name), cores: n(h.cpu?.cores), threads: n(h.cpu?.threads), socket: s(h.cpu?.socket) },
    ram: {
      slots: Math.min(64, n(h.ram?.slots)),
      max: n(h.ram?.max),
      sticks: l(h.ram?.sticks, x => ({
        slot: s(x?.slot),
        gb: n(x?.gb),
        type: s(x?.type, 20),
        mhz: n(x?.mhz),
        maker: s(x?.maker),
        part: s(x?.part),
      })),
    },
    gpus: l(h.gpus, x => ({ name: s(x?.name, 200), gb: n(x?.gb), virtual: !!x?.virtual })),
    disks: l(h.disks, x => ({ name: s(x?.name), gb: n(x?.gb), type: s(x?.type, 30) })),
    screens: l(h.screens, x => ({ name: s(x?.name, 60), w: n(x?.w), h: n(x?.h), inch: n(x?.inch), own: !!x?.own })),
    battery:
      h.battery && n(h.battery.health)
        ? { health: Math.min(100, n(h.battery.health)), cycles: n(h.battery.cycles) }
        : null,
    vols: l(h.vols, x => ({ name: s(x?.name), gb: n(x?.gb), free: n(x?.free) })),
  }
}

/** Updates a computer has waiting: how many, how many of those matter for safety, and their names. */
const cleanUpdates = (u: any) => {
  if (!u || typeof u !== 'object' || Array.isArray(u)) return null
  const n = (x: any) => Math.max(0, Math.min(9999, Math.round(+x) || 0))
  return {
    all: n(u.all),
    important: Math.min(n(u.all), n(u.important)),
    reboot: u.reboot === true,
    names: (Array.isArray(u.names) ? u.names : [])
      .slice(0, 60)
      .map((x: any) =>
        String(x ?? '')
          .trim()
          .slice(0, 160),
      )
      .filter(Boolean),
  }
}

/** Makes a safe, complete item out of anything: a form, the AI, a scan or a backup. */
export const clean = (t: string, v: any, old: any = {}): Item => {
  const s = (x: any, n = 160) =>
    String(x ?? '')
      .trim()
      .slice(0, n)
  const date = (x: any) => readDate(x)
  const pick = (x: any, l: string[], d: string) => (l.includes(x) ? x : d)
  const o = { ...old, ...v }
  const b: Item = { t, name: s(o.name) || 'Untitled', note: s(o.note, 600) }
  if (SIDED.includes(t)) b.area = pick(o.area, Object.keys(AREAS), '')
  if (t === 'asset')
    return {
      ...b,
      kind: pick(o.kind, KINDS, 'other'),
      where: s(o.where),
      bought: date(o.bought),
      term: pick(o.term, Object.keys(TERMS), ''),
      expires: date(o.expires),
      every: Math.max(0, Math.min(120, Math.round(+o.every) || 0)),
      asset: o.kind === 'license' ? s(o.asset) : '',
      host: s(o.host, 80).toLowerCase(),
      addr: /^[\d.]{7,15}$/.test(o.addr || '') ? o.addr : '',
      ssh: SSH.test(s(o.ssh, 250)) ? s(o.ssh, 250) : '',
      sshFrom: (Array.isArray(o.sshFrom) ? o.sshFrom : []).filter((x: any) => /^[\w-]{1,60}$/.test(x)).slice(0, 50),
      spec: Object.fromEntries(
        Object.keys(SPEC)
          .map(k => [k, s(o.spec?.[k], 300)])
          .filter(x => x[1]),
      ),
      scanned: date(o.scanned),
      later: s(o.later, 20),
      diskOk: typeof o.diskOk === 'number' && o.diskOk >= 0 ? o.diskOk : null,
      hw: cleanHw(o.hw),
      updates: cleanUpdates(o.updates),
    }
  if (t === 'place')
    // a name for somewhere you go, used on My day
    return {
      ...b,
      lat: Math.max(-90, Math.min(90, +o.lat || 0)),
      lon: Math.max(-180, Math.min(180, +o.lon || 0)),
      r: Math.max(30, Math.min(5000, +o.r || 150)),
    }
  if (t === 'app')
    // what an app or window counts as, used on My day
    return { ...b, group: s(o.group, 20), label: s(o.label, 60), whole: !!o.whole }
  if (t === 'service')
    return {
      ...b,
      kind: pick(o.kind, SERVICE_KINDS, 'system'),
      asset: s(o.asset),
      url: /^https?:\/\//.test(o.url || '') ? s(o.url, 300) : '',
      schedule: s(o.schedule, 80),
      state: pick(o.state, Object.keys(STATES), ''),
      off: !!o.off && ['stopped', 'failed'].includes(o.state),
      last: /^\d{4}-\d\d-\d\d \d\d:\d\d$/.test(o.last || '') ? o.last : '',
      auto: !!o.auto,
      what: s(o.what),
      group: s(o.group, 20),
      image: s(o.image),
      ports: (Array.isArray(o.ports) ? o.ports.join(',') : s(o.ports))
        .split(/[,\s]+/)
        .filter((p: string) => /^(127\.0\.0\.1:)?\d{1,5}$/.test(p))
        .slice(0, 12)
        .join(', '),
    }
  if (t === 'key') {
    const m = PUB.exec(s(o.pub, 4000))
    return {
      ...b,
      asset: s(o.asset),
      made: date(o.made),
      every: Math.max(0, Math.min(120, Math.round(+o.every) || 0)),
      pub: m ? [m[1], m[2], (m[3] || '').replace(/[^\w@.\-+:, ]/g, '')].join(' ').trim() : '',
    }
  }
  if (t === 'upkeep')
    return {
      ...b,
      kind: pick(o.kind, ['renewal', 'maintenance'], 'maintenance'),
      asset: s(o.asset),
      due: date(o.due),
      every: Math.max(0, Math.min(120, Math.round(+o.every) || 0)),
      times: Math.max(0, +old.times || +o.times || 0),
      closed: date(o.closed),
      later: s(o.later, 20),
    }
  return {
    ...b,
    t: 'quest',
    line: pick(o.line, Object.keys(LINES), o.size === 'boss' ? 'main' : o.side === 'hobby' ? 'hobby' : 'side'),
    due: date(o.due),
    done: date(o.done),
    steps: (Array.isArray(o.steps) ? o.steps : [])
      .slice(0, 30)
      .map((x: any) => (typeof x === 'string' ? { n: s(x), d: false } : { n: s(x?.n), d: !!x?.d }))
      .filter((x: any) => x.n),
  }
}

/** The item after somebody finishes it. Repeating reminders move on to their next date. */
export const finish = (v: Item): Item =>
  v.t === 'quest'
    ? { ...v, done: today(), steps: v.line === 'daily' ? v.steps.map((s: any) => ({ ...s, d: false })) : v.steps }
    : v.every
      ? { ...v, due: addMonths(v.kind === 'renewal' && v.due ? v.due : today(), v.every), times: (v.times || 0) + 1 }
      : { ...v, closed: today(), times: (v.times || 0) + 1 }
