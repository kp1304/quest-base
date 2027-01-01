// The list of apps on My day: each app once, with the windows, websites and channels inside it.
import type { Row } from '../model'
import type { AppTime } from './types'
import { byGroup } from './groups'
import { appName, isBrowser, pageOf, siteOf, windowName } from './names'
import { span } from './time'

/** What you said about an app (whole) or about a window or website in it. */
export const ruleOf = (rules: Row[], name: string, whole: boolean) =>
  rules.find(r => r.name.toLowerCase() === name.toLowerCase() && !!r.whole === whole)

/** The windows of an app, or the pages of a site, with what your AI said about them. */
const titlesOf = (l: AppTime[], n: number, site = '') => {
  const m = new Map<string, { name: string; seconds: number; about: string; channel: string; one: AppTime }>()
  for (const a of l) {
    const t = windowName(a.title, a.app)
    if (!t) continue
    const name = site ? pageOf(t, site) : t
    const x = m.get(name) || { name, seconds: 0, about: '', channel: '', one: a }
    x.seconds += a.seconds
    x.about ||= a.about || ''
    x.channel ||= a.channel || ''
    m.set(name, x)
  }
  return [...m.values()].sort((a, b) => b.seconds - a.seconds).slice(0, n)
}
/** YouTube channels and the like. */
const channelsOf = (l: AppTime[]) => {
  const m = new Map<string, number>()
  for (const a of l) if (a.channel) m.set(a.channel, (m.get(a.channel) || 0) + a.seconds)
  return [...m].map(([name, seconds]) => ({ name, seconds })).sort((a, b) => b.seconds - a.seconds)
}
/** The websites in a browser. */
const sitesOf = (l: AppTime[], rules: Row[]) => {
  const m = new Map<string, AppTime[]>()
  for (const a of l) {
    const w = siteOf(a.app, a.title, a.site)
    m.set(w, [...(m.get(w) || []), a])
  }
  return [...m]
    .map(([name, used]) => ({
      name,
      used,
      seconds: used.reduce((n, x) => n + x.seconds, 0),
      group: byGroup(used, rules).sort((a, b) => b.seconds - a.seconds)[0].group,
      pages: titlesOf(used, 6, name),
      channels: channelsOf(used),
    }))
    .sort((a, b) => b.seconds - a.seconds)
}

interface Used {
  app: string
  name: string
  /** What the computers call it. */
  raw: Set<string>
  seconds: number
  used: AppTime[]
}
/** The same app counts as one, whatever each computer calls it. */
export const appsOf = (used: AppTime[], rules: Row[]) => {
  const m = new Map<string, Used>()
  for (const a of used) {
    const app = appName(a.app)
    const x: Used = m.get(app) || {
      app,
      name: ruleOf(rules, app, true)?.label || app,
      raw: new Set(),
      seconds: 0,
      used: [],
    }
    x.seconds += a.seconds
    x.raw.add(a.app)
    x.used.push(a)
    m.set(app, x)
  }
  return [...m.values()]
    .sort((a, b) => b.seconds - a.seconds)
    .map(x => ({
      ...x,
      groups: byGroup(x.used, rules),
      sites: isBrowser(x.used[0].app) ? sitesOf(x.used, rules) : [],
      titles: titlesOf(x.used, 25),
    }))
}
export type AppRow = ReturnType<typeof appsOf>[number]
/** The first three, in one line. */
export const inside = (l: { name: string; seconds: number }[]) =>
  l
    .slice(0, 3)
    .map(x => `${x.name} ${span(x.seconds)}`)
    .join(', ') + (l.length > 3 ? `, and ${l.length - 3} more` : '')
