// What a computer or service needs from you, in one place for the Servers page and the dashboard.
import { computed } from 'vue'
import type { Row } from './model'
import { app, change, gear, services } from './store'

const some = (n: number, one: string) => `${n} ${one}${n === 1 ? '' : 's'}`
/** The updates waiting on a machine, in words. */
export const updateParts = (g: any): { text: string, calm?: boolean, safety?: boolean }[] => {
  const u = g?.updates, rest = u ? u.all - u.important : 0
  return !u ? [] : [...(u.important ? [{ text: some(u.important, 'important update'), safety: true }] : []), ...(rest ? [{ text: some(rest, u.important ? 'other update' : 'update'), calm: true }] : []), ...(u.reboot ? [{ text: 'Needs a restart' }] : [])]
}
export const updateText = (g: any) => updateParts(g).map((x, i) => i ? x.text.toLowerCase() : x.text).join(', ')
const OWN: Record<string, string[]> = { ssh: ['openssh-server'], sshd: ['openssh-server'], quest: [] }
/** Does this service itself have an update waiting? Only for programs the machine installs, not for containers. */
export const hasUpdate = (s: Row, machine?: any) => {
  const name = s.name.toLowerCase(), names: string[] = machine?.updates?.names || []
  return s.kind !== 'container' && s.kind !== 'cron' && names.some(n => { const p = n.toLowerCase().replace(/:.*$/, ''); return p === name || (OWN[name] || []).includes(p) || (name.length > 3 && p.startsWith(`${name}-`)) })
}
/** Disks with hardly any room left. */
export const fullDisks = (g: any): string[] => (g.hw?.vols || []).filter((v: any) => v.gb >= 5 && (v.gb - v.free) / v.gb >= .9).map((v: any) => `${v.name} is ${Math.round((v.gb - v.free) / v.gb * 100)}% full`)
export const needs = (g: any): string[] => [g.updates?.important && some(g.updates.important, 'important update'), g.updates?.reboot && 'needs a restart', ...fullDisks(g)].filter(Boolean) as string[]
export const needy = computed(() => gear.value.filter(g => needs(g).length))
export const stopped = computed(() => services.value.filter(s => s.state === 'stopped' && !s.off))
export const setOff = ({ id, ...s }: Row, off: boolean) => change([[id, { ...s, off } as any]], off ? `${s.name} is off on purpose now. It no longer asks for your attention.` : '')
/** The second server that fetches copies. It is worth a warning when its last good copy is over a day old. */
export const standbyLate = computed(() => !!app.standby && app.standby.good < Date.now() / 1000 - 86400)
