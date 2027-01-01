// One list of fields per kind of item. Adding, viewing and editing all draw from it, so a field
// has the same name and the same place everywhere.
import { GROUPS } from './purpose'
import { canSsh, readAddress, withPort } from './ssh'
import { cap, isAuto, KINDS, isTermed, LINES, PUB, readDate, SERVICE_KINDS, SPEC, STATES, TERMS } from './model'

export interface FieldDef {
  key: string
  label: string
  kind: 'text' | 'select' | 'date' | 'repeat' | 'gear' | 'url' | 'note' | 'key' | 'steps'
  options?: [string, string][]
  wide?: boolean
  placeholder?: string
  show?: (v: any) => boolean
}
const kinds = (l: string[]): [string, string][] => l.map(k => [k, k === 'license' ? 'Licence' : cap(k)])
const PARTS: Record<string, string[]> = {
  laptop: Object.keys(SPEC),
  desktop: Object.keys(SPEC),
  server: ['model', 'cpu', 'ram', 'disk', 'os'],
  phone: ['model', 'os', 'ram', 'disk', 'screen'],
  tablet: ['model', 'os', 'ram', 'disk', 'screen'],
  watch: ['model', 'os'],
  storage: ['model', 'disk', 'ram'],
  network: ['model'],
  screen: ['model', 'screen'],
  television: ['model', 'screen', 'os'],
  console: ['model', 'disk'],
  printer: ['model'],
  other: ['model'],
}
const note: FieldDef = { key: 'note', label: 'Notes', kind: 'note', wide: true }

export const FIELDS: Record<string, FieldDef[]> = {
  asset: [
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(KINDS) },
    { key: 'where', label: 'Where it is', kind: 'text', show: v => !['domain', 'license'].includes(v.kind) },
    {
      key: 'where',
      label: 'Provider',
      kind: 'text',
      placeholder: 'Who sells it',
      show: v => ['domain', 'license'].includes(v.kind),
    },
    {
      key: 'term',
      label: 'How long it lasts',
      kind: 'select',
      options: [['', 'Not filled in'], ...Object.entries(TERMS)],
      show: v => isTermed(v) || v.kind === 'server',
    },
    { key: 'expires', label: 'Runs until', kind: 'date', show: v => isTermed(v) && v.term !== 'perpetual' },
    {
      key: 'every',
      label: 'Renewed for',
      kind: 'repeat',
      show: v => isTermed(v) && ['auto', 'manual'].includes(v.term),
    },
    { key: 'asset', label: 'Installed on', kind: 'gear', show: v => v.kind === 'license' },
    { key: 'bought', label: 'Bought on', kind: 'date' },
    {
      key: 'host',
      label: 'Computer name',
      kind: 'text',
      show: v => ['laptop', 'desktop', 'server', 'storage'].includes(v.kind) || (!!v.host && !isAuto(v.host)),
    },
    { key: 'ssh', label: 'SSH address', kind: 'text', placeholder: 'kp@192.168.1.10', show: v => canSsh(v) },
    ...Object.entries(SPEC).map(([k, label]): FieldDef => ({
      key: 'spec.' + k,
      label,
      kind: 'text',
      show: v => !v.hw && (!!PARTS[v.kind]?.includes(k) || !!v.spec?.[k]),
    })),
    note,
  ],
  upkeep: [
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(['maintenance', 'renewal']) },
    { key: 'asset', label: 'For', kind: 'gear' },
    { key: 'due', label: 'Due', kind: 'date' },
    { key: 'every', label: 'Repeats', kind: 'repeat' },
    note,
  ],
  quest: [
    { key: 'line', label: 'Quest type', kind: 'select', options: Object.entries(LINES) },
    { key: 'due', label: 'Due', kind: 'date' },
    { key: 'steps', label: 'Steps', kind: 'steps', wide: true },
    note,
  ],
  service: [
    { key: 'what', label: 'What it is for', kind: 'text', wide: true, placeholder: 'Backs up the photos every night' },
    {
      key: 'group',
      label: 'Group',
      kind: 'select',
      options: [['', 'Automatic'], ...Object.entries(GROUPS).map(([k, g]): [string, string] => [k, g.name])],
    },
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(SERVICE_KINDS) },
    { key: 'asset', label: 'Runs on', kind: 'gear' },
    { key: 'state', label: 'State', kind: 'select', options: [['', 'Unknown'], ...Object.entries(STATES)] },
    { key: 'schedule', label: 'Schedule', kind: 'text' },
    { key: 'ports', label: 'Ports', kind: 'text', placeholder: '8080' },
    { key: 'url', label: 'Address', kind: 'url', wide: true, placeholder: 'https://' },
    note,
  ],
  key: [
    { key: 'asset', label: 'Belongs to', kind: 'gear', wide: true },
    { key: 'made', label: 'Made or last checked on', kind: 'date' },
    { key: 'every', label: 'Remind me to replace it', kind: 'repeat' },
    {
      key: 'pub',
      label: 'Public key',
      kind: 'key',
      wide: true,
      placeholder: 'ssh-ed25519 AAAA… the one line from the .pub file',
    },
    note,
  ],
}
export const getField = (v: any, key: string) =>
  key.startsWith('spec.') ? (v.spec?.[key.slice(5)] ?? '') : (v[key] ?? '')
export const setField = (v: any, key: string, x: any) => {
  if (key.startsWith('spec.')) (v.spec ||= {})[key.slice(5)] = x
  else v[key] = x
}

/** What is wrong with what was typed, per field. Also tidies what it can, such as the name of a key. */
export const checkFields = (type: string, d: any): Record<string, string> => {
  const errors: Record<string, string> = {}
  if (type === 'key') {
    if (/PRIVATE KEY/.test(d.pub)) {
      d.pub = ''
      errors.pub = 'That is a private key, so it was not saved. Paste the line from the file that ends in .pub.'
    } else {
      const m = PUB.exec((d.pub || '').trim())
      if (!m) errors.pub = 'That does not look like a public key. It should start with ssh-ed25519, ssh-rsa or similar.'
      else if (!d.name.trim()) d.name = m[3] || m[1]
    }
  }
  if (d.url && !/^https?:\/\//.test(d.url)) errors.url = 'The address should start with https:// or http://'
  if (d.ssh) d.ssh = withPort(d, d.ssh)
  if (d.ssh?.trim() && !readAddress(d.ssh)) errors.ssh = 'Write it as user@address, or user@address:port.'
  for (const f of (FIELDS[type] || []).filter(x => !x.show || x.show(d)))
    if (f.kind === 'date' && getField(d, f.key) && !readDate(getField(d, f.key)))
      errors[f.key] = 'Write it as yyyy-mm-dd, like 2027-03-14.'
  if (!d.name?.trim()) errors.name = 'Give it a name first.'
  return errors
}
