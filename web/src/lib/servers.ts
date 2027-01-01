// What a computer or service needs from you, in one place for the Servers page and the dashboard.
import { computed } from 'vue'
import type { Item, Row } from './model'
import { clock } from './model'
import { groupOf } from './purpose'
import { app, change, gear, services } from './store'

const some = (n: number, one: string) => `${n} ${one}${n === 1 ? '' : 's'}`
/** The updates waiting on a machine, in words. */
export const updateParts = (g: any): { text: string; calm?: boolean; safety?: boolean }[] => {
  const u = g?.updates
  const rest = u ? u.all - u.important : 0
  return !u
    ? []
    : [
        ...(u.important ? [{ text: some(u.important, 'important update'), safety: true }] : []),
        ...(rest ? [{ text: some(rest, u.important ? 'other update' : 'update'), calm: true }] : []),
        ...(u.reboot ? [{ text: 'Needs a restart' }] : []),
      ]
}
export const updateText = (g: any) =>
  updateParts(g)
    .map((x, i) => (i ? x.text.toLowerCase() : x.text))
    .join(', ')
/** How to install updates there. This website never does it itself. */
export const howToUpdate = (g: any): { command?: string; text: string } => {
  const os = String(g?.spec?.os || '')
  const command = /ubuntu|debian|mint|pop!|zorin|raspbian|elementary/i.test(os)
    ? 'sudo apt update && sudo apt upgrade'
    : /fedora|rhel|red hat|rocky|alma|centos/i.test(os)
      ? 'sudo dnf upgrade'
      : /arch|manjaro|endeavour/i.test(os)
        ? 'sudo pacman -Syu'
        : ''
  return command
    ? { command, text: 'It shows what it will install and asks first.' }
    : {
        text: /windows/i.test(os)
          ? 'On that computer, open Settings, then Windows Update, and press Check for updates.'
          : /mac/i.test(os)
            ? 'On that Mac, open System Settings, General, Software Update.'
            : 'Install them on that computer, with its own updater.',
      }
}
const OWN: Record<string, string[]> = { ssh: ['openssh-server'], sshd: ['openssh-server'], quest: [] }
/** Does this service itself have an update waiting? Only for programs the machine installs, not for containers. */
export const hasUpdate = (s: Row, machine?: any) => {
  const name = s.name.toLowerCase()
  const names: string[] = machine?.updates?.names || []
  return (
    s.kind !== 'container' &&
    s.kind !== 'cron' &&
    names.some(n => {
      const p = n.toLowerCase().replace(/:.*$/, '')
      return p === name || (OWN[name] || []).includes(p) || (name.length > 3 && p.startsWith(`${name}-`))
    })
  )
}
/* How full a disk is says little by itself: 92% of a large one still leaves plenty. So what counts is the room
   that is left. From 90% it is listed on Upkeep, under 10 GB it asks for you, and under 2 GB programs stop working. */
const FULL = 0.9
const TIGHT = 10
const STUCK = 2
const filling = (g: any): any[] => (g.hw?.vols || []).filter((v: any) => v.gb >= 5 && (v.gb - v.free) / v.gb >= FULL)
const least = (g: any) => Math.min(...filling(g).map(v => v.free))
/** You said that you know about its full disk. That holds until only half of the room from then is left. */
export const diskHidden = (g: any) => typeof g.diskOk === 'number' && filling(g).length > 0 && least(g) >= g.diskOk / 2
export const diskAsks = (g: any) => least(g) < TIGHT && !diskHidden(g)
export const hideDisk = ({ id, ...g }: Row, hide: boolean) =>
  change(
    [[id, { ...g, diskOk: hide ? least(g) : null } as any]],
    hide
      ? `The full disk of ${g.name} stays off Base, unless it gets clearly worse. You still find it under Upkeep.`
      : `Base tells you about the disk of ${g.name} again.`,
  )
/** Disks with little room left that you did not hide, or with `all` every disk that is nearly full. */
export const fullDisks = (g: any, all = false): string[] =>
  filling(g)
    .filter(v => all || (v.free < TIGHT && !diskHidden(g)))
    .map(
      v =>
        `${v.name === '/' ? 'main disk' : v.name} has ${v.free < 1 ? 'less than 1' : v.free} GB free (${Math.floor(((v.gb - v.free) / v.gb) * 100)}% full)`,
    )
export const stuck = (g: any) => least(g) < STUCK && !diskHidden(g)
/** The helper of a machine that does not answer now. What its last scan said may no longer be true. */
const silentOf = (g?: any) => (g?.host ? app.helpers.find(h => h.host === g.host && !h.online) : undefined)
/** Was this service found on a machine that does not answer now? */
export const isSilent = (s: Item) => !!s.auto && !!silentOf(app.items[s.asset])
/** A server is meant to be on all the time. A computer that is off is just off. */
export const offline = (g: any) => {
  const h = g.kind === 'server' && silentOf(g)
  return h && (h.seen ? `offline since ${clock(h.seen)}` : 'offline')
}
/** What a machine needs from you. With `all` also what can wait, for Upkeep. */
export const needs = (g: any, all = false): string[] =>
  [
    offline(g),
    g.updates?.important && some(g.updates.important, 'important update'),
    g.updates?.reboot && 'needs a restart',
    ...fullDisks(g, all),
  ].filter(Boolean) as string[]
export const needy = computed(() => gear.value.filter(g => needs(g).length))
export const machineCare = computed(() =>
  gear.value
    .filter(g => needs(g, true).length)
    .sort((a, b) => needs(b).length - needs(a).length || a.name.localeCompare(b.name)),
)
export const isBroken = (s: Item) => ['stopped', 'failed'].includes(s.state) && !s.off && !isSilent(s)
export const stopped = computed(() => services.value.filter(isBroken))
// Parts that only serve another app. Nobody opens these.
const PART =
  /^(apache2?|httpd|nginx|quest-php)$|php.*fpm|[-_](cron|worker|machine[-_]learning|web-?server|proxy)([-_]\d+)?$/i
/** Something you open or use yourself. A group or address that you filled in decides, otherwise its name does. */
export const isApp = (s: Row) =>
  s.state !== 'idle' &&
  !s.off &&
  (!!s.url || (['apps', 'ai', 'fun'].includes(groupOf(s)) && (!!s.group || !PART.test(s.name))))
export const setOff = ({ id, ...s }: Row, off: boolean) =>
  change(
    [[id, { ...s, off } as any]],
    off ? `${s.name} is off on purpose now. It no longer asks for your attention.` : '',
  )
/** The second server that fetches copies. It is worth a warning when its last good copy is over a day old. */
export const standbyLate = computed(() => !!app.standby && app.standby.good < Date.now() / 1000 - 86400)
