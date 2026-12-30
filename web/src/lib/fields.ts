// One list of fields per kind of item. Adding, viewing and editing all draw from it, so a field
// has the same name and the same place everywhere.
import { cap, isAuto, KINDS, LINES, SERVICE_KINDS, SPEC, STATES } from './model'

export interface FieldDef {
  key: string
  label: string
  kind: 'text' | 'select' | 'date' | 'repeat' | 'gear' | 'url' | 'note' | 'key' | 'steps'
  options?: [string, string][]
  wide?: boolean
  hint?: string
  show?: (v: any) => boolean
}
const kinds = (l: string[]): [string, string][] => l.map(k => [k, k === 'license' ? 'Licence' : cap(k)])
const PARTS: Record<string, string[]> = {
  laptop: Object.keys(SPEC), desktop: Object.keys(SPEC), server: ['model', 'cpu', 'ram', 'disk', 'os'],
  phone: ['model', 'os', 'ram', 'disk', 'screen'], storage: ['model', 'disk', 'ram'], network: ['model'], screen: ['model', 'screen'], other: ['model'],
}
const note: FieldDef = { key: 'note', label: 'Notes', kind: 'note', wide: true }

export const FIELDS: Record<string, FieldDef[]> = {
  asset: [
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(KINDS) },
    { key: 'where', label: 'Where it is', kind: 'text' },
    { key: 'bought', label: 'Bought on', kind: 'date' },
    { key: 'host', label: 'Computer name', kind: 'text', show: v => ['laptop', 'desktop', 'server', 'storage'].includes(v.kind) || (!!v.host && !isAuto(v.host)) },
    ...Object.entries(SPEC).map(([k, label]): FieldDef => ({ key: 'spec.' + k, label, kind: 'text', show: v => !v.hw && (!!PARTS[v.kind]?.includes(k) || !!v.spec?.[k]) })),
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
    { key: 'kind', label: 'Kind', kind: 'select', options: kinds(SERVICE_KINDS) },
    { key: 'asset', label: 'Runs on', kind: 'gear' },
    { key: 'state', label: 'State', kind: 'select', options: [['', 'Unknown'], ...Object.entries(STATES)] },
    { key: 'schedule', label: 'Schedule', kind: 'text' },
    { key: 'url', label: 'Address', kind: 'url', wide: true, hint: 'Starts with https://' },
    note,
  ],
  key: [
    { key: 'asset', label: 'Belongs to', kind: 'gear' },
    { key: 'pub', label: 'Public key', kind: 'key', wide: true, hint: 'The one line from the file that ends in .pub' },
    note,
  ],
}
export const getField = (v: any, key: string) => key.startsWith('spec.') ? v.spec?.[key.slice(5)] ?? '' : v[key] ?? ''
export const setField = (v: any, key: string, x: any) => { if (key.startsWith('spec.')) (v.spec ||= {})[key.slice(5)] = x; else v[key] = x }
