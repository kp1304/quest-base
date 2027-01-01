// The lists of files on your drives, kept on the server. See drives.php.
import { api } from './api'
import { gear } from './store'

export interface Drive {
  id: string
  name: string
  kind: string
  media: string
  look: string
  place: string
  area: string
  offsite: boolean
  host: string
  mount: string
  rel: string
  listing: number
  files: number
  bytes: number
  total: number
  free: number
  seen_at: number
  listed_at: number
  here: boolean
  health: Health | null
}
export interface Health {
  state: 'good' | 'warn' | 'bad'
  temp: number | null
  hours: number | null
  sectors: number | null
  wear: number | null
  disk: string
  at: number
}
export interface Mark {
  drive: string
  path: string
  level: 'keep' | 'skip'
}
export interface State {
  drives: Drive[]
  marks: Mark[]
  auto: string[]
  removed: { id: string; name: string }[]
}
export interface Folder {
  drive?: string
  path: string
  files: number
  bytes: number
}
export interface Found {
  drive?: string
  path?: string
  name: string
  size: number
  at: number
  copies: number
  ghost?: number
}
export interface Check {
  drive: string
  path: string
  files: number
  bytes: number
  copies: number
  kinds: number
  away: number
  good: number
  missing: { path: string; name: string; copies: number }[]
  on: Record<string, number>
}
export interface Risk {
  drive: string
  path: string
  files: number
  bytes: number
  photo: number
  video: number
  document: number
}

export const DRIVE_KINDS: Record<string, string> = {
  internal: 'Inside a computer',
  external: 'External disk',
  flash: 'Flash drive',
  nas: 'Network storage',
  cloud: 'Cloud',
  other: 'Something else',
}
/** What it is made of, or whose cloud it is. Each has its own picture, see DriveIcon.vue. */
export const LOOKS: Record<string, string> = {
  nvme: 'NVMe SSD',
  ssd: 'SSD',
  hdd: 'Hard disk',
  flash: 'Flash drive',
  card: 'Memory card',
  nas: 'Network storage',
  nextcloud: 'Nextcloud',
  google: 'Google Drive',
  onedrive: 'OneDrive',
  dropbox: 'Dropbox',
  icloud: 'iCloud',
}
const CLOUDS: [string, RegExp][] = [
  ['google', /^(google|g) ?drive\b/i],
  ['onedrive', /^one ?drive\b/i],
  ['nextcloud', /^nextcloud\b/i],
  ['dropbox', /^dropbox\b/i],
  ['icloud', /^icloud\b/i],
]
const cloudIn = (s: string) => CLOUDS.find(([, r]) => r.test(s))?.[0]
/** What it is by itself: a folder such as OneDrive shows its cloud, the rest what its helper found. */
export const foundLook = (d: Drive) =>
  (d.rel && cloudIn(d.rel.slice(d.rel.lastIndexOf('/') + 1))) ||
  d.media ||
  (d.kind === 'cloud'
    ? d.host
      ? cloudIn(d.mount) || cloudIn(d.name) || ''
      : 'nextcloud'
    : ['flash', 'nas'].includes(d.kind)
      ? d.kind
      : '')
export const lookOf = (d: Drive) => d.look || foundLook(d)

/* What a drive is called. One in a computer is always named together with that computer. */
export const computerName = (host: string) => gear.value.find(g => g.host === host)?.name || host
/** On the shelf of its own computer: a disk inside it, or something plugged into it now. */
export const homeOf = (d: Drive) =>
  d.kind === 'cloud' || d.kind === 'nas' || !d.host
    ? ''
    : d.here || !['external', 'flash'].includes(d.kind)
      ? d.host
      : ''
/** Its name without the computer, for where the computer is shown already. */
export const shortName = (d: Drive) => {
  const [, own, host] = /^(My folder|Home folder|Disk(?: [A-Z]:)?) (?:on|of) (\S+)$/.exec(d.name) || []
  if (!own) return d.name
  // A name the helper made up for a loose disk says where it was the first time, which is wrong later.
  if (own.startsWith('Disk') && ['external', 'flash'].includes(d.kind))
    return d.kind === 'flash' ? 'Flash drive' : 'External disk'
  return host === d.host ? own : d.name
}
/** Its name for everywhere else, such as "Data (D:) on Nova". */
export const fullName = (d: Drive) => {
  const name = shortName(d)
  const computer = computerName(d.host)
  const letter = /^[A-Z]:/i.exec(d.mount)?.[0]
  if (!d.host || ['external', 'flash', 'nas', 'cloud'].includes(d.kind)) return name
  return (
    name +
    (letter && !d.rel && !name.includes(letter) ? ` (${letter})` : '') +
    ([computer, d.host].some(x => name.toLowerCase().includes(x.toLowerCase())) ? '' : ` on ${computer}`)
  )
}
export interface Group {
  id: string
  name: string
  art: string
  host: string
  on: boolean
  seen: number
  drives: Drive[]
}
/** The drives by computer, then what is not plugged in, what is on the network, and the clouds. */
export const groupsOf = (list: Drive[]): Group[] => {
  const by = (id: string, name: string, art: string, drives: Drive[], host = ''): Group => ({
    id,
    name,
    art,
    host,
    on: drives.some(d => d.here),
    seen: Math.max(0, ...drives.map(d => d.seen_at)),
    drives,
  })
  const rest = list.filter(d => !homeOf(d))
  const cloud = rest.filter(d => d.kind === 'cloud')
  const nas = rest.filter(d => d.kind === 'nas')
  return [
    ...[...new Set(list.map(homeOf).filter(Boolean))]
      .map(h => {
        const k = gear.value.find(g => g.host === h)?.kind
        return by(
          `pc-${h}`,
          computerName(h),
          ['laptop', 'server'].includes(k) ? k : 'desktop',
          list.filter(d => homeOf(d) === h),
          h,
        )
      })
      .sort((a, b) => +b.on - +a.on || a.name.localeCompare(b.name)),
    by(
      'loose',
      'Not plugged in',
      'usb',
      rest.filter(d => !cloud.includes(d) && !nas.includes(d)),
    ),
    by('nas', 'On your network', 'storage', nas),
    by('cloud', 'Clouds', 'domain', cloud),
  ].filter(g => g.drives.length)
}
export const HEALTH = { good: 'Healthy', warn: 'Keep an eye on it', bad: 'Failing' }
export const HEALTH_LOOK = { good: 'success', warn: 'warning', bad: 'destructive' } as const
export const count = (n: number, one = 'file', many = 'files') => `${n.toLocaleString('en')} ${n === 1 ? one : many}`
const time = (h: number) =>
  h < 48
    ? `${h} hours`
    : h < 17520
      ? `${Math.round(h / 24).toLocaleString('en')} days`
      : `${(h / 8766).toFixed(1)} years`
/** The numbers behind it, in words. */
export const healthText = (h: Health) =>
  [
    h.disk,
    h.temp != null && `${h.temp} °C`,
    h.hours && `switched on for ${time(h.hours)}`,
    h.sectors
      ? `${h.sectors.toLocaleString('en')} damaged ${h.sectors === 1 ? 'spot' : 'spots'}`
      : h.sectors === 0 && 'no damaged spots',
    h.wear != null && `${h.wear}% worn`,
  ]
    .filter(Boolean)
    .join(', ')
export const drives = (op = 'drives', more: Record<string, any> = {}): Promise<State> => api({ op, ...more })
/** Where a file is on the computer its drive was last in, written the way that computer writes it. */
export const placeOf = (d: Drive, path: string, name = '') => {
  if (d.kind === 'cloud' && !d.host) return '/' + [path, name].filter(Boolean).join('/')
  const windows = /^[A-Z]:|^\\\\/i.test(d.mount)
  const parts = [d.rel, path, name].filter(Boolean).join('/')
  return windows
    ? d.mount.replace(/\\?$/, '\\') + parts.replace(/\//g, '\\')
    : d.mount.replace(/\/$/, '').replace(/^\/System\/Volumes\/Data(?=\/|$)/, '') + '/' + parts
}
/** The mark that counts for a folder: its own, or the nearest one above it. */
export const markOf = (marks: Mark[], drive: string, path: string) =>
  marks
    .filter(m => m.drive === drive && (m.path === '' || m.path === path || path.startsWith(m.path + '/')))
    .sort((a, b) => b.path.length - a.path.length)[0]
