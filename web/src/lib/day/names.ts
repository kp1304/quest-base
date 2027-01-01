// Names people recognise for apps, windows and websites.

const NAMES: Record<string, string> = Object.fromEntries(
  `
code,code-url-handler,code-oss,visual studio code=VS Code|codium,vscodium=VSCodium|cursor=Cursor|jetbrains-phpstorm,phpstorm,phpstorm64=PhpStorm|devenv=Visual Studio
chrome,google-chrome,google-chrome-stable,com.google.chrome=Chrome|chromium,chromium-browser,org.chromium.chromium=Chromium|msedge,microsoft-edge,com.microsoft.edge=Edge|firefox,firefox_firefox,org.mozilla.firefox,navigator=Firefox|brave,brave-browser,com.brave.browser=Brave
org.gnome.ptyxis,ptyxis,org.gnome.ptyxis.devel,org.gnome.terminal,gnome-terminal-server,gnome-terminal,org.gnome.console,kgx,windowsterminal,openconsole,xterm,org.kde.konsole=Terminal|powershell,pwsh=PowerShell|cmd=Command Prompt
org.gnome.nautilus,nautilus,org.kde.dolphin,thunar=Files|explorer=File Explorer|org.gnome.texteditor,gnome-text-editor,gedit=Text Editor|notepad++=Notepad++|org.gnome.settings,gnome-control-center,systemsettings=Settings|org.gnome.software,snap-store,snap-store_snap-store=App Center
org.gnome.evince,evince,org.gnome.papers=Document Viewer|org.gnome.loupe,org.gnome.eog,eog=Image Viewer|org.gnome.showtime,org.gnome.totem,totem=Videos|org.gnome.shell.extensions,com.mattjakeman.extensionmanager,extension-manager=Extensions|org.gnome.systemmonitor,gnome-system-monitor,net.nokyan.resources=System Monitor|taskmgr=Task Manager
winword=Word|powerpnt=PowerPoint|excel=Excel|olk,outlook=Outlook|libreoffice-writer=LibreOffice Writer|libreoffice-calc=LibreOffice Calc|libreoffice-impress=LibreOffice Impress|soffice,soffice.bin,libreoffice,libreoffice-startcenter=LibreOffice
steamwebhelper,steam=Steam|parsecd,parsec=Parsec|obs64,com.obsproject.studio=OBS|vlc=VLC|org.telegram.desktop,telegramdesktop,telegram-desktop=Telegram|ms-teams,msteams=Teams|whatsapp.root,whatsapp=WhatsApp|thunderbird_thunderbird,org.mozilla.thunderbird=Thunderbird
filezilla=FileZilla|winscp=WinSCP|putty=PuTTY|dbeaver,dbeaver-ce,io.dbeaver.dbeavercommunity=DBeaver|heidisql=HeidiSQL|beekeeper-studio=Beekeeper Studio|gimp-2.10,gimp-3.0,org.gimp.gimp=GIMP|org.inkscape.inkscape=Inkscape|qgis,org.qgis.qgis=QGIS|cherrystudio=Cherry Studio
slaythespire2=Slay the Spire 2|warp-taskbar,cloudflare-warp-gui=Cloudflare WARP|opencode=OpenCode|applicationframehost=Windows app|shellexperiencehost,searchhost,startmenuexperiencehost=Windows menu|lockapp=Lock screen|unknown=Unnamed app`
    .split(/[|\n]/)
    .filter(Boolean)
    .flatMap(l => {
      const i = l.lastIndexOf('=')
      return l
        .slice(0, i)
        .split(',')
        .map(k => [k, l.slice(i + 1)])
    }),
)
/** "org.gnome.TextEditor", "steam_app_570" or "beekeeper-studio.exe" as somebody would say it. */
export const appName = (raw: string) => {
  const a = raw.replace(/\.(exe|desktop|appimage)$/i, '').trim()
  const low = a.toLowerCase()
  if (NAMES[raw.toLowerCase()] || NAMES[low]) return NAMES[raw.toLowerCase()] || NAMES[low]
  // Websites installed as an app: chrome-claude.ai__new-Default
  const site = /^(?:chrome|chromium|msedge|brave|crx)-+(?:www\.)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)_/i.exec(a)?.[1]
  if (site) return site
  if (/^steam_app_\d+$/i.test(a)) return 'Steam game'
  // Reverse web addresses, such as com.example.CoolApp: the last part that says something
  const parts = /^[a-z][\w-]*(\.[\w-]+){2,}$/i.test(a) ? a.split('.').slice(2) : [a]
  const last =
    parts.filter(p => !/^(desktop|client|app|application|devel|stable|root)$/i.test(p)).at(-1) || parts.at(-1)!
  const half = last.split('_')
  const word = half.length === 2 && half[0] === half[1] ? half[0] : last // snap: spotify_spotify
  if (NAMES[word.toLowerCase()]) return NAMES[word.toLowerCase()]
  const text = word
    .replace(/[-_]+/g, ' ')
    .replace(/([a-z])([A-Z][a-z])/g, '$1 $2')
    .trim()
  return text.replace(/(^|\s)([a-z])/g, (_, s, c) => s + c.toUpperCase()) || raw
}
const ENDS =
  /\s+[-–—|]\s+(Google Chrome|Chromium|Mozilla Firefox|Firefox|(\S+ - )?Microsoft\S* Edge|Brave|Opera|Vivaldi|Safari|Visual Studio Code|VSCodium|Cursor|Mozilla Thunderbird)$/
/** A window's name without counters, spinners and the name of its app. Only ever cuts, so rules still find it. */
export const windowName = (t: string, app = '') => {
  let s = t
    .replace(/^\s*(?:\(\d+\+?\)|\[\d+\]|[●•*✳✶✻✽✢·◐◓◑◒⠀-⣿]+)\s*/u, '')
    .replace(ENDS, '')
    .trim()
  const n = app && appName(app)
  const end = n && [` - ${n}`, ` — ${n}`, ` – ${n}`].find(e => s.toLowerCase().endsWith(e.toLowerCase()))
  if (end) s = s.slice(0, -end.length).trim()
  if (n === 'Terminal') s = s.replace(/^[\w.-]+@[\w.-]+:\s*/, '')
  return n && s.toLowerCase() === n.toLowerCase() ? '' : s
}

/* browsers: the site is what matters, not the browser */
const SITES: [RegExp, string][] = [
  [/youtube music$/i, 'YouTube Music'],
  [/youtube( studio)?$/i, 'YouTube'],
  [/netflix$/i, 'Netflix'],
  [/spotify/i, 'Spotify'],
  [/twitch$/i, 'Twitch'],
  [/tiktok/i, 'TikTok'],
  [/whatsapp/i, 'WhatsApp'],
  [/telegram/i, 'Telegram'],
  [/\bgmail$|@gmail\.com/i, 'Gmail'],
  [/outlook/i, 'Outlook'],
  [/facebook$/i, 'Facebook'],
  [/instagram/i, 'Instagram'],
  [/reddit$|: r\//i, 'Reddit'],
  [/\/ x$|\/ twitter$/i, 'X'],
  [/linkedin/i, 'LinkedIn'],
  [/github/i, 'GitHub'],
  [/stack overflow$/i, 'Stack Overflow'],
  [/laravel/i, 'Laravel'],
  [/cloudflare/i, 'Cloudflare'],
  [/hostinger|hpanel/i, 'Hostinger'],
  [/phpmyadmin/i, 'phpMyAdmin'],
  [/nextcloud$/i, 'Nextcloud'],
  [/quest base$/i, 'Quest base'],
  [/figma$/i, 'Figma'],
  [/canva$/i, 'Canva'],
  [/google (docs|dokumen)$/i, 'Google Docs'],
  [/google (sheets|spreadsheet)$/i, 'Google Sheets'],
  [/google (slides|slide)$/i, 'Google Slides'],
  [/google drive$/i, 'Google Drive'],
  [/google (maps)$/i, 'Google Maps'],
  [/google (search|penelusuran)$|penelusuran google$/i, 'Google Search'],
  [/claude$|^claude\b/i, 'Claude'],
  [/chatgpt/i, 'ChatGPT'],
  [/gemini$/i, 'Gemini'],
  [/tokopedia/i, 'Tokopedia'],
  [/shopee/i, 'Shopee'],
  [/wikipedia/i, 'Wikipedia'],
  [/duolingo/i, 'Duolingo'],
  [/^(new tab|tab baru|start page|new private tab)$/i, 'New tab'],
]
export const BROWSER = /chrome|firefox|edge|safari|brave|opera|vivaldi|zen\b|arc\b/
export const isBrowser = (app: string) => BROWSER.test(app.toLowerCase())
/** The website of a browser window, or '' for any other app. Most sites put their name last: "Song - YouTube Music". */
export const siteOf = (app: string, title: string, given?: string | null) => {
  if (!isBrowser(app)) return ''
  const t = windowName(title, app)
  const known = SITES.find(s => s[0].test(t))?.[1]
  if (known || given || !t) return known || given || 'No name'
  const parts = t.split(/\s+[-–—|·•:]\s+/)
  const last = parts.at(-1)!.trim()
  return parts.length > 1 && last.length <= 30 && last.split(' ').length <= 4 ? last : 'Other pages'
}
/** The rest of the name, without the site at its end. */
export const pageOf = (title: string, site: string) => {
  const i = title.toLowerCase().lastIndexOf(site.toLowerCase())
  return i > 3 && i + site.length === title.length ? title.slice(0, i).replace(/[\s\-–—|·•:/]+$/, '') || title : title
}
