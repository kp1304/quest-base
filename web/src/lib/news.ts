// News from the sites you follow, and what in it is about things you use. See news.php.
import { computed } from 'vue'
import type { Worker } from '@/components/ModelSelect.vue'
import { gear, isHere, services } from './store'

export interface Feed { id: number, url: string, name: string, ok_at: number, error: string, has: number }
export interface News { id: number, feed: number, title: string, link: string, at: number, score: number, read: number, kept: number, about: string, text: string }
export interface NewsState { feeds: Feed[], items: News[], likes: string, ai: Worker | null, on: boolean, waiting: number }

/** Sites to start with. Each address was checked on 2026-12-31. */
export const IDEAS = [
  { name: 'Laravel News', about: 'Laravel and PHP', url: 'https://feed.laravel-news.com/' },
  { name: 'selfh.st', about: 'Self-hosting, every week', url: 'https://selfh.st/rss/' },
  { name: 'BleepingComputer', about: 'Security problems and leaks', url: 'https://www.bleepingcomputer.com/feed/' },
  { name: 'Antara', about: 'Indonesian news', url: 'https://www.antaranews.com/rss/terkini.xml' },
  { name: 'NASA', about: 'Space', url: 'https://www.nasa.gov/feed/' },
]

// Products worth matching. Only the ones that show up in your own gear and services are used, and it is
// done by comparing words, not by the AI, so a warning is never made up or missed by a small model.
const PRODUCTS = ['Nextcloud', 'Synology', 'Laravel', 'Filament', 'Ubuntu', 'Windows', 'macOS', 'iPhone', 'iOS', 'Android', 'Cloudflare', 'Docker', 'Traefik', 'Portainer', 'Apache', 'nginx', 'PHP', 'MySQL', 'MariaDB', 'PostgreSQL', 'Redis', 'WordPress', 'Snipe-IT', 'Hostinger', 'Rumahweb', 'IDCloudHost', 'GitHub', 'GitLab', 'Obsidian', 'Ollama', 'Steam', 'Sunshine', 'Jellyfin', 'Plex', 'Immich', 'Vaultwarden', 'Bitwarden', 'Tailscale', 'ZeroTier', 'WireGuard', 'TP-Link', 'FiberHome', 'MikroTik', 'Office', 'NVIDIA', 'Minecraft', 'Proxmox', 'TrueNAS', 'Grafana', 'cPanel']
const ALSO: Record<string, RegExp> = { 'TP-Link': /\bdeco\b/i, macOS: /\bmac(book| ?os| laptop| mini)?\b/i, Office: /\boffice \d/i }
const word = (p: string) => new RegExp(`(^|[^\\p{L}\\p{N}])${p.replace(/\./g, '\\.')}($|[^\\p{L}\\p{N}])`, /^[a-z]*[A-Z]{2,}$|^(Office|Windows|Steam|Sunshine|Traefik)$/.test(p) ? 'u' : 'iu')
export const mine = computed(() => {
  const all = [...gear.value, ...services.value].filter(isHere).map(x => [x.name, x.what, x.kind, ...Object.values(x.spec || {})].filter(v => typeof v === 'string').join(' ')).join(' \n ')
  return PRODUCTS.filter(p => word(p).test(all) || ALSO[p]?.test(all)).map(name => ({ name, find: word(name) }))
})
const DANGER = /\b(CVE-\d|vulnerabilit|exploit|zero[- ]?day|security (flaw|bug|fix|update|patch|hole)|breach|ransomware|malware|backdoor|hacked|kerentanan|celah keamanan|kebocoran|peretas|diretas)/i
/** What you use that this is about, and whether it is a warning. */
export const touches = (n: News) => { const name = mine.value.find(p => p.find.test(n.title))?.name || ''; return { name, danger: !!name && DANGER.test(`${n.title} ${n.text}`) } }
/** Worth your time: a warning about something you use, or what the AI says fits you. */
export const forYou = (n: News) => n.score > 0 || !!touches(n).name
