// One day: the points a phone sent become stays, and app time becomes groups.
import type { Row } from './model'

export interface Point { device: string, at: number, lat: number, lon: number, acc: number | null, batt: number | null }
export interface Tracker { id: string, name: string, asset: string, paused: number, seen: number, linked: number, points: number }
export interface AppTime { host: string, app: string, title: string, seconds: number }
export interface Day { points: Point[], trackers: Tracker[], apps: AppTime[], days: { day: string, app: string, title: string, seconds: number }[], hosts: { host: string, seen: number }[] }
export interface Stay { device: string, lat: number, lon: number, from: number, to: number, open: boolean, points: number }

/** Metres between two points. */
export const metres = (a: { lat: number, lon: number }, b: { lat: number, lon: number }) => {
  const r = Math.PI / 180, x = (b.lon - a.lon) * r * Math.cos((a.lat + b.lat) / 2 * r), y = (b.lat - a.lat) * r
  return Math.hypot(x, y) * 6371000
}
/** The start and end of a day where you are, in Unix seconds. */
export const bounds = (day: string) => { const [y, m, d] = day.split('-').map(Number); return { from: +new Date(y, m - 1, d) / 1000, to: +new Date(y, m - 1, d + 1) / 1000 } }
export const move = (day: string, n: number) => { const [y, m, d] = day.split('-').map(Number), x = new Date(y, m - 1, d + n); return [x.getFullYear(), x.getMonth() + 1, x.getDate()].map(v => String(v).padStart(2, '0')).join('-') }

/** Phones only report after moving, so a stay lasts until the first point somewhere else. */
export const stays = (points: Point[], from: number, to: number, now = Date.now() / 1000): Stay[] => {
  const out: Stay[] = []
  for (const device of new Set(points.map(p => p.device))) {
    // A very rough fix would look like a trip across town.
    const list = points.filter(p => p.device === device && (p.acc ?? 0) <= 1000).sort((a, b) => a.at - b.at), groups: Stay[] = []
    for (const p of list) {
      const g = groups.at(-1)
      if (g && metres(g, p) <= Math.max(200, Math.min(500, p.acc || 0))) { g.lat += (p.lat - g.lat) / ++g.points; g.lon += (p.lon - g.lon) / g.points; g.to = p.at }
      else { if (g) g.to = p.at; groups.push({ device, lat: p.lat, lon: p.lon, from: p.at, to: p.at, open: false, points: 1 }) }
    }
    const last = groups.at(-1)
    if (last && last.to < to) { last.open = true; last.to = Math.min(now, to) }
    out.push(...groups.filter(g => g.to > from && g.from < to).map(g => ({ ...g, from: Math.max(g.from, from), to: Math.min(g.to, to) })))
  }
  return out.filter(g => g.to - g.from >= 600 || g.open).sort((a, b) => a.from - b.from)
}
export const placeAt = (at: { lat: number, lon: number }, places: Row[]) => places.map(p => ({ p, m: metres(at, p as any) })).filter(x => x.m <= (x.p.r || 150) + 50).sort((a, b) => a.m - b.m)[0]?.p

export const hm = (unix: number) => new Date(unix * 1000).toTimeString().slice(0, 5)
export const span = (s: number) => { const m = Math.round(s / 60), h = Math.floor(m / 60); return h ? m % 60 ? `${h} h ${m % 60} min` : `${h} h` : `${Math.max(1, m)} min` }

/* what the time was for */
export const GROUPS: Record<string, { name: string, colour: string }> = {
  work: { name: 'Work', colour: '#35b8dc' }, learn: { name: 'Learning', colour: '#3dc49a' }, fun: { name: 'Games and video', colour: '#e8659d' },
  talk: { name: 'Chat and mail', colour: '#d9b53f' }, ai: { name: 'AI', colour: '#9b7ff0' }, web: { name: 'Other browsing', colour: '#6f8cff' }, other: { name: 'Other', colour: '#8f86ad' },
}
const KNOWN: [RegExp, string][] = [
  [/claude|chatgpt|gemini|copilot|ollama|open webui/, 'ai'],
  [/youtube|netflix|twitch|spotify|vlc|steam|epic games|discord.*voice|parsec|moonlight|minecraft|valorant|genshin|roblox|\bgame|disney\+|bilibili|tiktok|instagram|facebook|reddit/, 'fun'],
  [/whatsapp|telegram|discord|slack|teams|zoom|meet\b|gmail|outlook|thunderbird|\bmail\b|messenger|\bline\b/, 'talk'],
  [/duolingo|laracasts|udemy|coursera|tutorial|documentation|\bdocs\b|wikipedia|w3schools|\bmdn\b|stack overflow/, 'learn'],
  [/code|phpstorm|sublime|notepad|terminal|powershell|cmd\.exe|putty|konsole|iterm|warp|github|gitlab|laravel|filament|phpmyadmin|dbeaver|heidisql|tableplus|figma|cloudflare|hostinger|localhost|word|excel|powerpoint|libreoffice|google (docs|sheets|slides)|canva|docker|laragon|filezilla|winscp|postman|quest base|nextcloud|obsidian/, 'work'],
]
const BROWSER = /chrome|firefox|edge|safari|brave|opera|vivaldi|zen\b|arc\b/
/** Your own rules first, the longest one that fits. A rule is a piece of an app's or window's name. */
export const groupOf = (app: string, title: string, rules: Row[]) => {
  const t = title.toLowerCase(), a = app.toLowerCase()
  const own = rules.filter(r => { const n = r.name.toLowerCase(); return n === a || t.includes(n) }).sort((x, y) => (t.includes(y.name.toLowerCase()) ? 1000 : 0) + y.name.length - (t.includes(x.name.toLowerCase()) ? 1000 : 0) - x.name.length)[0]
  if (own && GROUPS[own.group]) return own.group as string
  if (BROWSER.test(a)) return KNOWN.find(k => k[0].test(t))?.[1] || 'web'
  return KNOWN.find(k => k[0].test(a))?.[1] || KNOWN.find(k => k[0].test(t))?.[1] || 'other'
}
const NAMES: Record<string, string> = { 'code': 'VS Code', 'chrome': 'Chrome', 'msedge': 'Edge', 'firefox': 'Firefox', 'explorer': 'File Explorer', 'windowsterminal': 'Terminal', 'winword': 'Word', 'powerpnt': 'PowerPoint', 'google-chrome': 'Chrome', 'org.gnome.nautilus': 'Files' }
export const appName = (a: string) => { const b = a.replace(/\.exe$/i, ''); return NAMES[b.toLowerCase()] || b.charAt(0).toUpperCase() + b.slice(1) }
export const windowName = (t: string) => t.replace(/^\(\d+\)\s*/, '').replace(/\s+[-–—]\s+(Google Chrome|Mozilla Firefox|Microsoft\S* Edge|Personal - Microsoft\S* Edge|Brave|Opera|Safari)$/, '')
export const byGroup = (list: { app: string, title: string, seconds: number }[], rules: Row[]) => {
  const out: Record<string, number> = {}
  for (const x of list) { const g = groupOf(x.app, x.title, rules); out[g] = (out[g] || 0) + x.seconds }
  return Object.keys(GROUPS).filter(g => out[g]).map(g => ({ group: g, seconds: out[g] }))
}
