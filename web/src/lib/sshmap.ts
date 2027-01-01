// Works out the map on the SSH keys page: a dot for every device, server and stray key, and an arrow from
// where somebody logs in to where they get in. Three things are put together:
//   in      what a device has in authorized_keys: whose key may log in there
//   known   what it has in known_hosts: servers it has been to
//   goes    the names in its SSH settings: servers it is set up for
// The helper sends these with its scan. Here they are only compared, and nothing is changed on any device.
import { isHidden, reveal } from './hidden'
import type { Row } from './model'
import { hash } from './model'
import { canSsh, readAddress } from './ssh'

export interface Dot {
  id: string
  name: string
  /** gear: in your Gear. server: a place you go that is not. key: may log in somewhere, but nobody knows whose it is. */
  type: 'gear' | 'server' | 'key'
  kind: string
  /** Outside your home network. */
  away: boolean
  /** The other names and addresses it is known by. */
  names: string[]
}
export interface Line {
  id: string
  from: string
  to: string
  /** key: its key is in the list there. ticked: only chosen on this page. been: it went there or is set up to, and no more is known. */
  how: 'key' | 'ticked' | 'been'
  away: boolean
  /** The names of the keys that open it. */
  keys: string[]
  /** As whom it logs in there. */
  users: string[]
  /** Every key on it may only do certain things there. */
  limited: boolean
  /** It has been there: the server is in its known_hosts. */
  been: boolean
  /** There is a name for it in its SSH settings. */
  set: boolean
}
export interface SshMap {
  dots: Dot[]
  lines: Line[]
  /** Connections with something on the other side, personal or work. */
  elsewhere: number
  /** Devices that did not tell anything about SSH yet. */
  silent: string[]
}

/** "[10.0.0.5]:8022" and "10.0.0.5" are one machine, so the port does not count. */
const bare = (name: string) =>
  name
    .replace(/^\[(.+)\](:\d+)?$/, '$1')
    .replace(/%.*$/, '')
    .toLowerCase()
const HOME =
  /^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|::1$|f[cd][0-9a-f]{2}:|fe80:)/i
/** An address inside your own network, ZeroTier and Tailscale too, or a name without a dot. */
export const isHome = (name: string) =>
  HOME.test(name) ||
  /\.(local|lan|home|internal|home\.arpa)$/i.test(name) ||
  (!name.includes('.') && !name.includes(':'))
const bodyOf = (pub: string) => pub.split(' ').slice(0, 2).join(' ')
const SITES = ['github.com', 'gitlab.com', 'codeberg.org', 'bitbucket.org', 'ssh.github.com']

/** Gives scrambled names back when they are one of `names`. Remembered, also when it is none of them, because this is the slow part. */
const answers = new Map<string, string>()
let asked = ''
const unhide = (hidden: string, names: string[]) => {
  const now = names.join()
  if (now !== asked) for (const [k, v] of answers) if (!v) answers.delete(k)
  asked = now
  if (!answers.has(hidden)) answers.set(hidden, reveal(hidden, names))
  return answers.get(hidden)!
}

interface Place {
  from: string
  names: string[]
  ids: string[]
  user: string
  /** From its SSH settings, and not from where it has been. */
  set: boolean
}
/** All servers a device knows, each once. A server has up to three identities, so up to three lines here. */
const placesOf = (d: Row): Place[] => {
  const out: Place[] = d.sshSeen.goes.map((g: any) => ({
    from: d.id,
    names: [g.host, g.name],
    ids: [],
    user: g.user,
    set: true,
  }))
  for (const k of d.sshSeen.known) out.push({ from: d.id, names: k.name.split(','), ids: [k.id], user: '', set: false })
  return out
}
/** What you typed as the address in Gear, and what the device said itself. */
const namesOf = (g: Row) =>
  [g.addr, readAddress(g.ssh)?.host, g.host, g.kind === 'domain' ? g.name : ''].filter(Boolean).map(x => bare(x))

/** Everything in Gear and every key, and which gear is on the side you look at. */
export const sshMap = (gear: Row[], keys: Row[], isHere: (x: Row) => boolean): SshMap => {
  const byId = new Map(gear.map(g => [g.id, g]))
  const telling = gear.filter(g => g.sshSeen && isHere(g))
  const dots = new Map<string, Dot>()
  const lines = new Map<string, Line>()
  const elsewhere = new Set<string>()
  const gearDot = (g: Row) => {
    const names = namesOf(g)
    const address = readAddress(g.ssh)?.host || g.addr
    dots.set(g.id, {
      id: g.id,
      name: g.name,
      type: 'gear',
      kind: g.kind,
      away: g.kind === 'domain' || (!!address && !isHome(address)),
      names: [...new Set(names)],
    })
  }
  /** An arrow, or a count when one end of it is on the other side. */
  const connect = (from: string, to: string, how: Line['how'], more: Partial<Line> = {}) => {
    if (from === to) return
    const ends = [byId.get(from), byId.get(to)].filter(Boolean) as Row[]
    if (!ends.every(isHere)) return void elsewhere.add(`${from}>${to}`)
    for (const g of ends) if (!dots.has(g.id)) gearDot(g)
    const id = `${from}>${to}`
    const l = lines.get(id)
    if (!l) {
      const away = !!dots.get(from)?.away !== !!dots.get(to)?.away
      lines.set(id, { id, from, to, how, away, keys: [], users: [], limited: false, been: false, set: false, ...more })
      return
    }
    l.been ||= !!more.been
    l.set ||= !!more.set
    if (how === 'key' && l.how === 'key') l.limited = l.limited && !!more.limited
    l.keys = [...new Set([...l.keys, ...(more.keys || [])])]
    l.users = [...new Set([...l.users, ...(more.users || [])])]
  }

  for (const g of gear) if (isHere(g) && (g.sshSeen || (canSsh(g) && keys.some(k => k.asset === g.id)))) gearDot(g)

  // Whose keys may log in.
  for (const d of telling)
    for (const k of d.sshSeen.in) {
      const body = bodyOf(k.key)
      const known = keys.filter(x => bodyOf(x.pub) === body)
      const more = { limited: k.limited, users: [d.sshSeen.user].filter(Boolean) }
      const owners = known.filter(x => byId.has(x.asset))
      for (const o of owners) connect(o.asset, d.id, 'key', { ...more, keys: [o.name] })
      if (owners.length) continue
      const id = 'key-' + hash(body)
      const name = known[0]?.name || k.note || 'Key without a name'
      dots.set(id, {
        id,
        name,
        type: 'key',
        kind: 'key',
        away: false,
        names: k.note && k.note !== name ? [k.note] : [],
      })
      connect(id, d.id, 'key', { ...more, keys: [name] })
    }

  // What was ticked under Connect devices, where nothing shows that it was done.
  for (const d of gear.filter(isHere))
    for (const from of d.sshFrom || [])
      if (byId.has(from) && lines.get(`${from}>${d.id}`)?.how !== 'key') connect(from, d.id, 'ticked')

  // Where they have been. First scrambled names are looked up, then names and identities are put together.
  const places = telling.flatMap(placesOf)
  const owner = new Map<string, string>() // an identity or a name, and the gear it belongs to
  for (const g of gear)
    for (const x of [...(g.sshSeen?.own || []), ...namesOf(g)]) if (!owner.has(x)) owner.set(x, g.id)
  const plain = new Set([...SITES, ...gear.flatMap(namesOf)])
  const ports = new Set([2222, 8022])
  for (const g of gear) ports.add(readAddress(g.ssh)?.port || 2222)
  for (const d of telling) for (const g of d.sshSeen.goes) ports.add(g.port)
  for (const p of places) for (const n of p.names) if (!isHidden(n)) plain.add(bare(n))
  ports.delete(22)
  const withPorts = (names: string[]) => names.flatMap(n => [n, ...[...ports].map(p => `[${n}]:${p}`)])
  const nets = new Set(
    [...plain].filter(n => HOME.test(n) && /^\d+\.\d+\.\d+\.\d+$/.test(n)).map(n => n.replace(/\d+$/, '')),
  )
  const nearby = [...nets].flatMap(n => Array.from({ length: 254 }, (_, i) => n + (i + 1)))
  const tries = [...new Set([...withPorts([...plain]), ...withPorts(nearby)])]
  const seenPlain = new Set(places.filter(p => !p.names.some(isHidden)).flatMap(p => p.ids))
  for (const p of places)
    p.names = p.names.flatMap(n => {
      if (!isHidden(n)) return [bare(n)]
      if (p.ids.some(i => owner.has(i) || seenPlain.has(i))) return [] // known by its identity already
      const name = unhide(n, tries)
      return name ? [bare(name)] : []
    })

  // Places with a name or an identity in common are one server.
  const groups: Place[][] = []
  for (const p of places) {
    const marks = (x: Place) => [...x.names, ...x.ids]
    const mine = new Set(marks(p))
    const same = groups.filter(g => g.some(x => marks(x).some(m => mine.has(m))))
    for (const g of same) groups.splice(groups.indexOf(g), 1)
    groups.push([...same.flat(), p])
  }
  const aliases = new Set(telling.flatMap(d => d.sshSeen.goes.map((g: any) => bare(g.name))))
  for (const group of groups) {
    const names = [...new Set(group.flatMap(p => p.names))]
    let to = [...names, ...group.flatMap(p => p.ids)].map(m => owner.get(m)).find(Boolean)
    if (!to && names.length) {
      // A real name says most, then the short name somebody gave it, and a bare address the least.
      const real = names.filter(n => !aliases.has(n) || n.includes('.'))
      const name = real.find(n => !/^[\d.]+$|:/.test(n)) || names.find(n => aliases.has(n)) || names[0]
      to = 'at-' + hash(name)
      const away = !(real.length ? real : names).some(isHome)
      dots.set(to, { id: to, name, type: 'server', kind: 'server', away, names: names.filter(n => n !== name) })
    } else if (!to) {
      // Scrambled names that are nowhere in your home cannot be told apart, so they are one dot per device.
      to = `hidden-${group[0].from}`
      const count = +(dots.get(to)?.names[0] || 0) + 1
      dots.set(to, { id: to, name: 'Hidden names', type: 'server', kind: 'hidden', away: true, names: [`${count}`] })
    }
    for (const p of group) connect(p.from, to, 'been', { been: !p.set, set: p.set, users: p.user ? [p.user] : [] })
  }

  const silent = gear.filter(g => isHere(g) && canSsh(g) && !g.sshSeen && (g.host || dots.has(g.id))).map(g => g.name)
  return { dots: [...dots.values()], lines: [...lines.values()], elsewhere: elsewhere.size, silent }
}
