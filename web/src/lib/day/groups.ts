// What the time was for: work, games, chat, and so on.
import type { Row } from '../model'
import type { Window } from './types'
import { appName, BROWSER, siteOf } from './names'

export const GROUPS: Record<string, { name: string; colour: string }> = {
  work: { name: 'Work', colour: 'var(--viz-1)' },
  game: { name: 'Games', colour: 'var(--viz-2)' },
  web: { name: 'Other browsing', colour: 'var(--viz-3)' },
  fun: { name: 'Video, music and social', colour: 'var(--viz-4)' },
  talk: { name: 'Chat and mail', colour: 'var(--viz-5)' },
  learn: { name: 'Learning', colour: 'var(--viz-6)' },
  ai: { name: 'AI', colour: 'var(--viz-7)' },
  other: { name: 'Other', colour: 'var(--viz-8)' },
}
/** The big picture: three kinds of time, for the clock. */
export const KINDS: Record<string, { name: string; groups: string[]; colour: string }> = {
  work: { name: 'Work', groups: ['work', 'learn', 'ai'], colour: 'var(--viz-1)' },
  play: { name: 'Games and fun', groups: ['game', 'fun'], colour: 'var(--viz-2)' },
  rest: { name: 'Chat and browsing', groups: ['web', 'talk', 'other'], colour: 'var(--viz-3)' },
}
export const kindOf = (group: string) => Object.keys(KINDS).find(k => KINDS[k].groups.includes(group)) || 'rest'
const KNOWN: [RegExp, string][] = [
  [/claude|chatgpt|gemini|copilot|ollama|open webui/, 'ai'],
  [
    /steam|epic games|parsec|moonlight|minecraft|valorant|slay the spire|hacknet|genshin|roblox|\bgames?\b|gameplay/,
    'game',
  ],
  [/youtube|netflix|twitch|spotify|vlc|discord.*voice|disney\+|bilibili|tiktok|instagram|facebook|reddit/, 'fun'],
  [/whatsapp|telegram|discord|slack|teams|zoom|meet\b|gmail|outlook|thunderbird|\bmail\b|messenger|\bline\b/, 'talk'],
  [
    /duolingo|laracasts|udemy|coursera|tutorial|documentation|\bdocs\b|wikipedia|w3schools|\bmdn\b|stack overflow/,
    'learn',
  ],
  [
    /code|phpstorm|sublime|text editor|notepad|terminal|powershell|cmd\.exe|putty|konsole|iterm|warp|github|gitlab|laravel|filament|phpmyadmin|dbeaver|heidisql|tableplus|figma|cloudflare|hostinger|localhost|word|excel|powerpoint|libreoffice|google (docs|sheets|slides)|canva|docker|laragon|filezilla|winscp|postman|quest base|nextcloud|obsidian/,
    'work',
  ],
]
/** Your own rules first, then apps known here, then your AI, then a guess from the name. A window's rule goes before its app's. A rule is a whole app, or a piece of a window's name. */
export const groupOf = ({ app, title, site, grp }: Omit<Window, 'seconds'>, rules: Row[]) => {
  const w = siteOf(app, title, site).toLowerCase()
  const t = title.toLowerCase()
  const a = app.toLowerCase()
  const full = appName(app).toLowerCase()
  const own = rules
    .filter(r => {
      const n = r.name.toLowerCase()
      return GROUPS[r.group] && (r.whole ? n === full : n === a || n === w || t.includes(n))
    })
    .sort((x, y) => (y.whole ? 0 : 1000) + y.name.length - (x.whole ? 0 : 1000) - x.name.length)[0]
  if (own) return own.group as string
  const sure = BROWSER.test(a) ? '' : KNOWN.find(k => k[0].test(a) || k[0].test(full))?.[1]
  if (sure) return sure
  if (grp && GROUPS[grp]) return grp
  if (BROWSER.test(a)) return KNOWN.find(k => k[0].test(t) || k[0].test(full))?.[1] || 'web'
  return KNOWN.find(k => k[0].test(t))?.[1] || 'other'
}
export const byGroup = (list: Window[], rules: Row[]) => {
  const out: Record<string, number> = {}
  for (const x of list) {
    const g = groupOf(x, rules)
    out[g] = (out[g] || 0) + x.seconds
  }
  return Object.keys(GROUPS)
    .filter(g => out[g])
    .map(g => ({ group: g, seconds: out[g] }))
}
/** From most to least time. */
export const biggest = (x: Record<string, number>) => Object.entries(x).sort((a, b) => b[1] - a[1])
