// Makes a safe, complete item out of anything: a form, the AI, a scan or a backup. Like validation rules in
// Laravel, except that it never refuses. What is wrong or unknown is left out or replaced.
import type { Item } from './types'
import { addMonths, readDate, today } from './dates'
import { TERMS } from './terms'
import { AREAS, KINDS, LINES, PUB, SERVICE_KINDS, SIDED, SPEC, STATES } from './types'

const SSH = /^[a-z_][\w.-]{0,31}@[a-z0-9](?:[a-z0-9.-]{0,200}[a-z0-9])?(?::\d{1,5})?$/i

const text = (x: any, max = 160) =>
  String(x ?? '')
    .trim()
    .slice(0, max)
/** A whole number of months, at most ten years. 0 is never. */
const months = (x: any) => Math.max(0, Math.min(120, Math.round(+x) || 0))
const pick = (x: any, allowed: string[], otherwise: string) => (allowed.includes(x) ? x : otherwise)
const list = (x: any): any[] => (Array.isArray(x) ? x : [])

/** The parts inside a computer. */
const cleanHw = (h: any) => {
  if (!h || typeof h !== 'object' || Array.isArray(h)) return null
  const s = (x: any, n = 120) => text(x, n)
  const n = (x: any) => Math.max(0, +x || 0)
  const l = (x: any, f: (y: any) => any) => list(x).slice(0, 32).map(f)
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
    names: list(u.names)
      .slice(0, 60)
      .map(x => text(x))
      .filter(Boolean),
  }
}

/** What a device says about SSH: who may log in there, and where it has been. See lib/sshmap.ts. */
const cleanSeen = (x: any) => {
  if (!x || typeof x !== 'object' || Array.isArray(x)) return null
  const word = (v: any, max = 255) => text(v, max).replace(/[^\w.:,|+/=[\]%*@-]/g, '')
  const print = (v: any) => (/^[\w+/]{43}$/.test(v) ? v : '') // the fingerprint of a server
  return {
    user: text(x.user, 64),
    own: list(x.own).slice(0, 12).map(print).filter(Boolean),
    in: list(x.in)
      .slice(0, 100)
      .map(y => ({ key: text(y?.key, 4000), note: text(y?.note, 80), limited: !!y?.limited }))
      .filter(y => PUB.test(y.key)),
    known: list(x.known)
      .slice(0, 150)
      .map(y => ({ name: word(y?.name), id: print(y?.id) }))
      .filter(y => y.name && y.id),
    goes: list(x.goes)
      .slice(0, 60)
      .map(y => ({ name: word(y?.name), host: word(y?.host), user: word(y?.user, 64), port: +y?.port || 22 }))
      .filter(y => y.host),
    closed: !!x.closed,
  }
}

/** The fields of each type, besides name, note and side. `old` is how the item was before. */
const FIELDS: Record<string, (o: any, old: any) => Record<string, any>> = {
  asset: o => ({
    kind: pick(o.kind, KINDS, 'other'),
    where: text(o.where),
    bought: readDate(o.bought),
    term: pick(o.term, Object.keys(TERMS), ''),
    expires: readDate(o.expires),
    every: months(o.every),
    asset: o.kind === 'license' ? text(o.asset) : '',
    host: text(o.host, 80).toLowerCase(),
    addr: /^[\d.]{7,15}$/.test(o.addr || '') ? o.addr : '',
    ssh: SSH.test(text(o.ssh, 250)) ? text(o.ssh, 250) : '',
    sshFrom: list(o.sshFrom)
      .filter(x => /^[\w-]{1,60}$/.test(x))
      .slice(0, 50),
    spec: Object.fromEntries(
      Object.keys(SPEC)
        .map(k => [k, text(o.spec?.[k], 300)])
        .filter(x => x[1]),
    ),
    scanned: readDate(o.scanned),
    later: text(o.later, 20),
    diskOk: typeof o.diskOk === 'number' && o.diskOk >= 0 ? o.diskOk : null,
    hw: cleanHw(o.hw),
    updates: cleanUpdates(o.updates),
    sshSeen: cleanSeen(o.sshSeen),
  }),
  // a name for somewhere you go, used on My day
  place: o => ({
    lat: Math.max(-90, Math.min(90, +o.lat || 0)),
    lon: Math.max(-180, Math.min(180, +o.lon || 0)),
    r: Math.max(30, Math.min(5000, +o.r || 150)),
  }),
  // what an app or window counts as, used on My day
  app: o => ({ group: text(o.group, 20), label: text(o.label, 60), whole: !!o.whole }),
  service: o => ({
    kind: pick(o.kind, SERVICE_KINDS, 'system'),
    asset: text(o.asset),
    url: /^https?:\/\//.test(o.url || '') ? text(o.url, 300) : '',
    schedule: text(o.schedule, 80),
    state: pick(o.state, Object.keys(STATES), ''),
    off: !!o.off && ['stopped', 'failed'].includes(o.state),
    last: /^\d{4}-\d\d-\d\d \d\d:\d\d$/.test(o.last || '') ? o.last : '',
    auto: !!o.auto,
    what: text(o.what),
    group: text(o.group, 20),
    image: text(o.image),
    ports: (Array.isArray(o.ports) ? o.ports.join(',') : text(o.ports))
      .split(/[,\s]+/)
      .filter((p: string) => /^(127\.0\.0\.1:)?\d{1,5}$/.test(p))
      .slice(0, 12)
      .join(', '),
  }),
  key: o => {
    const m = PUB.exec(text(o.pub, 4000))
    return {
      asset: text(o.asset),
      made: readDate(o.made),
      every: months(o.every),
      pub: m ? [m[1], m[2], (m[3] || '').replace(/[^\w@.\-+:, ]/g, '')].join(' ').trim() : '',
    }
  },
  upkeep: (o, old) => ({
    kind: pick(o.kind, ['renewal', 'maintenance'], 'maintenance'),
    asset: text(o.asset),
    due: readDate(o.due),
    every: months(o.every),
    times: Math.max(0, +old.times || +o.times || 0),
    closed: readDate(o.closed),
    later: text(o.later, 20),
  }),
  quest: o => ({
    line: pick(o.line, Object.keys(LINES), o.size === 'boss' ? 'main' : o.side === 'hobby' ? 'hobby' : 'side'), // size and side: how it was in old versions
    due: readDate(o.due),
    done: readDate(o.done),
    steps: list(o.steps)
      .slice(0, 30)
      .map(x => (typeof x === 'string' ? { n: text(x), d: false } : { n: text(x?.n), d: !!x?.d }))
      .filter(x => x.n),
  }),
}

/** What is in `v` goes over `old`, and then every field is checked. A type that is not known becomes a quest. */
export const clean = (type: string, v: any, old: any = {}): Item => {
  const t = FIELDS[type] ? type : 'quest'
  const o = { ...old, ...v }
  return {
    t,
    name: text(o.name) || 'Untitled',
    note: text(o.note, 600),
    ...(SIDED.includes(t) && { area: pick(o.area, Object.keys(AREAS), '') }),
    ...FIELDS[t](o, old),
  }
}

/** The item after somebody finishes it. Repeating reminders move on to their next date. */
export const finish = (v: Item): Item =>
  v.t === 'quest'
    ? { ...v, done: today(), steps: v.line === 'daily' ? v.steps.map((s: any) => ({ ...s, d: false })) : v.steps }
    : v.every
      ? { ...v, due: addMonths(v.kind === 'renewal' && v.due ? v.due : today(), v.every), times: (v.times || 0) + 1 }
      : { ...v, closed: today(), times: (v.times || 0) + 1 }
