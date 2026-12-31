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
  [/youtube|netflix|twitch|spotify|vlc|steam|epic games|discord.*voice|parsec|moonlight|minecraft|valorant|slay the spire|genshin|roblox|\bgame|disney\+|bilibili|tiktok|instagram|facebook|reddit/, 'fun'],
  [/whatsapp|telegram|discord|slack|teams|zoom|meet\b|gmail|outlook|thunderbird|\bmail\b|messenger|\bline\b/, 'talk'],
  [/duolingo|laracasts|udemy|coursera|tutorial|documentation|\bdocs\b|wikipedia|w3schools|\bmdn\b|stack overflow/, 'learn'],
  [/code|phpstorm|sublime|text editor|notepad|terminal|powershell|cmd\.exe|putty|konsole|iterm|warp|github|gitlab|laravel|filament|phpmyadmin|dbeaver|heidisql|tableplus|figma|cloudflare|hostinger|localhost|word|excel|powerpoint|libreoffice|google (docs|sheets|slides)|canva|docker|laragon|filezilla|winscp|postman|quest base|nextcloud|obsidian/, 'work'],
]
const BROWSER = /chrome|firefox|edge|safari|brave|opera|vivaldi|zen\b|arc\b/
/** Your own rules first, a window's before its app's. A rule is a whole app, or a piece of a window's name. */
export const groupOf = (app: string, title: string, rules: Row[]) => {
  const t = title.toLowerCase(), a = app.toLowerCase()
  const full = appName(app).toLowerCase(), own = rules.filter(r => { const n = r.name.toLowerCase(); return GROUPS[r.group] && (r.whole ? n === full : n === a || t.includes(n)) }).sort((x, y) => (y.whole ? 0 : 1000) + y.name.length - (x.whole ? 0 : 1000) - x.name.length)[0]
  if (own) return own.group as string
  if (BROWSER.test(a)) return KNOWN.find(k => k[0].test(t) || k[0].test(full))?.[1] || 'web'
  return KNOWN.find(k => k[0].test(a) || k[0].test(full))?.[1] || KNOWN.find(k => k[0].test(t))?.[1] || 'other'
}
/* names people recognise */
const NAMES: Record<string, string> = Object.fromEntries(`
code,code-url-handler,code-oss,visual studio code=VS Code|codium,vscodium=VSCodium|cursor=Cursor|jetbrains-phpstorm,phpstorm,phpstorm64=PhpStorm|devenv=Visual Studio
chrome,google-chrome,google-chrome-stable,com.google.chrome=Chrome|chromium,chromium-browser,org.chromium.chromium=Chromium|msedge,microsoft-edge,com.microsoft.edge=Edge|firefox,firefox_firefox,org.mozilla.firefox,navigator=Firefox|brave,brave-browser,com.brave.browser=Brave
org.gnome.ptyxis,ptyxis,org.gnome.ptyxis.devel,org.gnome.terminal,gnome-terminal-server,gnome-terminal,org.gnome.console,kgx,windowsterminal,openconsole,xterm,org.kde.konsole=Terminal|powershell,pwsh=PowerShell|cmd=Command Prompt
org.gnome.nautilus,nautilus,org.kde.dolphin,thunar=Files|explorer=File Explorer|org.gnome.texteditor,gnome-text-editor,gedit=Text Editor|notepad++=Notepad++|org.gnome.settings,gnome-control-center,systemsettings=Settings|org.gnome.software,snap-store,snap-store_snap-store=App Center
org.gnome.evince,evince,org.gnome.papers=Document Viewer|org.gnome.loupe,org.gnome.eog,eog=Image Viewer|org.gnome.showtime,org.gnome.totem,totem=Videos|org.gnome.shell.extensions,com.mattjakeman.extensionmanager,extension-manager=Extensions|org.gnome.systemmonitor,gnome-system-monitor,net.nokyan.resources=System Monitor|taskmgr=Task Manager
winword=Word|powerpnt=PowerPoint|excel=Excel|olk,outlook=Outlook|libreoffice-writer=LibreOffice Writer|libreoffice-calc=LibreOffice Calc|libreoffice-impress=LibreOffice Impress|soffice,soffice.bin,libreoffice,libreoffice-startcenter=LibreOffice
steamwebhelper,steam=Steam|parsecd,parsec=Parsec|obs64,com.obsproject.studio=OBS|vlc=VLC|org.telegram.desktop,telegramdesktop,telegram-desktop=Telegram|ms-teams,msteams=Teams|whatsapp.root,whatsapp=WhatsApp|thunderbird_thunderbird,org.mozilla.thunderbird=Thunderbird
filezilla=FileZilla|winscp=WinSCP|putty=PuTTY|dbeaver,dbeaver-ce,io.dbeaver.dbeavercommunity=DBeaver|heidisql=HeidiSQL|beekeeper-studio=Beekeeper Studio|gimp-2.10,gimp-3.0,org.gimp.gimp=GIMP|org.inkscape.inkscape=Inkscape|qgis,org.qgis.qgis=QGIS|cherrystudio=Cherry Studio
slaythespire2=Slay the Spire 2|warp-taskbar,cloudflare-warp-gui=Cloudflare WARP|opencode=OpenCode|applicationframehost=Windows app|shellexperiencehost,searchhost,startmenuexperiencehost=Windows menu|lockapp=Lock screen|unknown=Unnamed app`
  .split(/[|\n]/).filter(Boolean).flatMap(l => { const i = l.lastIndexOf('='); return l.slice(0, i).split(',').map(k => [k, l.slice(i + 1)]) }))
/** "org.gnome.TextEditor", "steam_app_570" or "beekeeper-studio.exe" as somebody would say it. */
export const appName = (raw: string) => {
  const a = raw.replace(/\.(exe|desktop|appimage)$/i, '').trim(), low = a.toLowerCase()
  if (NAMES[raw.toLowerCase()] || NAMES[low]) return NAMES[raw.toLowerCase()] || NAMES[low]
  // Websites installed as an app: chrome-claude.ai__new-Default
  const site = /^(?:chrome|chromium|msedge|brave|crx)-+(?:www\.)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)_/i.exec(a)?.[1]
  if (site) return site
  if (/^steam_app_\d+$/i.test(a)) return 'Steam game'
  // Reverse web addresses, such as com.example.CoolApp: the last part that says something
  const parts = /^[a-z][\w-]*(\.[\w-]+){2,}$/i.test(a) ? a.split('.').slice(2) : [a]
  const last = parts.filter(p => !/^(desktop|client|app|application|devel|stable|root)$/i.test(p)).at(-1) || parts.at(-1)!
  const half = last.split('_'), word = half.length === 2 && half[0] === half[1] ? half[0] : last // snap: spotify_spotify
  if (NAMES[word.toLowerCase()]) return NAMES[word.toLowerCase()]
  const text = word.replace(/[-_]+/g, ' ').replace(/([a-z])([A-Z][a-z])/g, '$1 $2').trim()
  return text.replace(/(^|\s)([a-z])/g, (_, s, c) => s + c.toUpperCase()) || raw
}
const ENDS = /\s+[-–—|]\s+(Google Chrome|Chromium|Mozilla Firefox|Firefox|(\S+ - )?Microsoft\S* Edge|Brave|Opera|Vivaldi|Safari|Visual Studio Code|VSCodium|Cursor|Mozilla Thunderbird)$/
/** A window's name without counters, spinners and the name of its app. Only ever cuts, so rules still find it. */
export const windowName = (t: string, app = '') => {
  let s = t.replace(/^\s*(?:\(\d+\+?\)|\[\d+\]|[●•*✳✶✻✽✢·◐◓◑◒⠀-⣿]+)\s*/u, '').replace(ENDS, '').trim()
  const n = app && appName(app), end = n && [` - ${n}`, ` — ${n}`, ` – ${n}`].find(e => s.toLowerCase().endsWith(e.toLowerCase()))
  if (end) s = s.slice(0, -end.length).trim()
  if (n === 'Terminal') s = s.replace(/^[\w.-]+@[\w.-]+:\s*/, '')
  return n && s.toLowerCase() === n.toLowerCase() ? '' : s
}
export const byGroup = (list: { app: string, title: string, seconds: number }[], rules: Row[]) => {
  const out: Record<string, number> = {}
  for (const x of list) { const g = groupOf(x.app, x.title, rules); out[g] = (out[g] || 0) + x.seconds }
  return Object.keys(GROUPS).filter(g => out[g]).map(g => ({ group: g, seconds: out[g] }))
}
