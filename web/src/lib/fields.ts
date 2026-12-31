// One list of fields per kind of item. Adding, viewing and editing all draw from it, so a field
// has the same name and the same place everywhere.
import { GROUPS } from './purpose'
import { canSsh } from './ssh'
import { AREAS, cap, isAuto, KINDS, isTermed, LINES, SERVICE_KINDS, SPEC, STATES, TERMS } from './model'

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
  laptop: Object.keys(SPEC), desktop: Object.keys(SPEC), server: ['model', 'cpu', 'ram', 'disk', 'os'],
  phone: ['model', 'os', 'ram', 'disk', 'screen'], storage: ['model', 'disk', 'ram'], network: ['model'], screen: ['model', 'screen'], other: ['model'],
}
const area: FieldDef = { key: 'area', label: 'Personal or work', kind: 'select', options: [['', 'Not sorted yet'], ...Object.entries(AREAS)] }
const follows: FieldDef = { ...area, options: [['', 'Same as its machine'], ...Object.entries(AREAS)] }
const note: FieldDef = { key: 'note', label: 'Notes', kind: 'note', wide: true }

export const FIELDS: Record<string, FieldDef[]> = {
  asset: [
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(KINDS) },
    area,
    { key: 'where', label: 'Where it is', kind: 'text', show: v => !['domain', 'license'].includes(v.kind) },
    { key: 'where', label: 'Provider', kind: 'text', placeholder: 'Who sells it', show: v => ['domain', 'license'].includes(v.kind) },
    { key: 'term', label: 'How long it lasts', kind: 'select', options: [['', 'Not filled in'], ...Object.entries(TERMS)], show: v => isTermed(v) || v.kind === 'server' },
    { key: 'expires', label: 'Runs until', kind: 'date', show: v => isTermed(v) && v.term !== 'perpetual' },
    { key: 'every', label: 'Renewed for', kind: 'repeat', show: v => isTermed(v) && ['auto', 'manual'].includes(v.term) },
    { key: 'asset', label: 'Installed on', kind: 'gear', show: v => v.kind === 'license' },
    { key: 'bought', label: 'Bought on', kind: 'date' },
    { key: 'host', label: 'Computer name', kind: 'text', show: v => ['laptop', 'desktop', 'server', 'storage'].includes(v.kind) || (!!v.host && !isAuto(v.host)) },
    { key: 'ssh', label: 'SSH address', kind: 'text', placeholder: 'kp@192.168.1.10', show: v => canSsh(v) },
    ...Object.entries(SPEC).map(([k, label]): FieldDef => ({ key: 'spec.' + k, label, kind: 'text', show: v => !v.hw && (!!PARTS[v.kind]?.includes(k) || !!v.spec?.[k]) })),
    note,
  ],
  upkeep: [
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(['maintenance', 'renewal']) },
    { key: 'asset', label: 'For', kind: 'gear' },
    { ...follows, show: v => !!v.asset },
    { ...area, show: v => !v.asset },
    { key: 'due', label: 'Due', kind: 'date' },
    { key: 'every', label: 'Repeats', kind: 'repeat' },
    note,
  ],
  quest: [
    { key: 'line', label: 'Quest type', kind: 'select', options: Object.entries(LINES) },
    area,
    { key: 'due', label: 'Due', kind: 'date' },
    { key: 'steps', label: 'Steps', kind: 'steps', wide: true },
    note,
  ],
  service: [
    { key: 'what', label: 'What it is for', kind: 'text', wide: true, placeholder: 'Backs up the photos every night' },
    { key: 'group', label: 'Group', kind: 'select', options: [['', 'Automatic'], ...Object.entries(GROUPS).map(([k, g]): [string, string] => [k, g.name])] },
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(SERVICE_KINDS) },
    { key: 'asset', label: 'Runs on', kind: 'gear' },
    { ...follows, show: v => !!v.asset },
    { ...area, show: v => !v.asset },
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
    { key: 'pub', label: 'Public key', kind: 'key', wide: true, placeholder: 'ssh-ed25519 AAAA… the one line from the .pub file' },
    note,
  ],
}
export const getField = (v: any, key: string) => key.startsWith('spec.') ? v.spec?.[key.slice(5)] ?? '' : v[key] ?? ''
export const setField = (v: any, key: string, x: any) => { if (key.startsWith('spec.')) (v.spec ||= {})[key.slice(5)] = x; else v[key] = x }
