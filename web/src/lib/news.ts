// News from the sites you follow, and what in it is about things you use. See news.php.
import { computed } from 'vue'
import type { Worker } from '@/components/ModelSelect.vue'
import { gear, isHere, services } from './store'

export interface Feed {
  id: number
  url: string
  name: string
  ok_at: number
  error: string
  has: number
}
export interface News {
  id: number
  feed: number
  title: string
  link: string
  at: number
  score: number
  read: number
  kept: number
  about: string
  text: string
}
export interface NewsState {
  feeds: Feed[]
  items: News[]
  likes: string
  ai: Worker | null
  on: boolean
  waiting: number
  find: boolean
  block: string
  sites: Found[]
}
/** A site that was found and tested for you. See newsfind.php. */
export interface Found {
  id: number
  url: string
  name: string
  topic: string
  about: string
}

/** Sites to start with, and the words in "What I like" that they are for. Each address was checked on 2027-01-01. */
export const IDEAS = [
  { name: 'Laravel News', about: 'Laravel and PHP', url: 'https://feed.laravel-news.com/', fits: /laravel|\bphp\b/i },
  { name: 'PHP', about: 'New versions of PHP', url: 'https://www.php.net/feed.atom', fits: /\bphp\b/i },
  { name: 'Docker', about: 'Docker and containers', url: 'https://www.docker.com/feed/', fits: /docker|container/i },
  {
    name: 'selfh.st',
    about: 'Self-hosting, every week',
    url: 'https://selfh.st/rss/',
    fits: /self.?host|home ?(lab|server)/i,
  },
  {
    name: 'Path of Exile 2',
    about: 'News from its makers',
    url: 'https://store.steampowered.com/feeds/news/app/2694490',
    fits: /\bpoe ?2?\b|path of exile/i,
  },
  {
    name: 'GamingOnLinux',
    about: 'Steam, Steam Deck and games on Linux',
    url: 'https://www.gamingonlinux.com/article_rss.php',
    fits: /steam|linux/i,
  },
  {
    name: 'PC Gamer',
    about: 'PC games and hardware',
    url: 'https://www.pcgamer.com/rss/',
    fits: /steam|\bgam(e|es|ing)\b/i,
  },
  {
    name: 'OMG! Ubuntu',
    about: 'Ubuntu on the desktop',
    url: 'https://www.omgubuntu.co.uk/feed',
    fits: /ubuntu|linux/i,
  },
  {
    name: 'Ubuntu Blog',
    about: 'Ubuntu and Ubuntu Server, from its makers',
    url: 'https://ubuntu.com/blog/feed',
    fits: /ubuntu/i,
  },
  { name: 'Fedora Magazine', about: 'Fedora', url: 'https://fedoramagazine.org/feed/', fits: /fedora/i },
  { name: "Tom's Hardware", about: 'PC hardware', url: 'https://www.tomshardware.com/feeds/all', fits: /hardware/i },
  {
    name: 'Jagat Review',
    about: 'PC hardware in Indonesia, in Indonesian',
    url: 'https://www.jagatreview.com/feed/',
    fits: /hardware/i,
  },
  {
    name: 'New Atlas',
    about: 'New technology and science',
    url: 'https://newatlas.com/index.rss',
    fits: /future|technolog|teknologi|scien/i,
  },
  {
    name: 'MIT Technology Review',
    about: 'Where technology is going',
    url: 'https://www.technologyreview.com/feed/',
    fits: /future|technolog|teknologi|\bai\b/i,
  },
  {
    name: 'TechCrunch AI',
    about: 'AI',
    url: 'https://techcrunch.com/category/artificial-intelligence/feed/',
    fits: /\bai\b|artificial intel/i,
  },
  {
    name: 'Reactor',
    about: 'Science fiction and fantasy',
    url: 'https://reactormag.com/feed/',
    fits: /sci-?\s?fi|science fiction|fantasy/i,
  },
  { name: 'Antara', about: 'Indonesian news', url: 'https://www.antaranews.com/rss/terkini.xml', fits: /indonesia/i },
  {
    name: 'Antara Surabaya',
    about: 'News from Surabaya',
    url: 'https://jatim.antaranews.com/rss/surabaya.xml',
    fits: /surabaya/i,
  },
  {
    name: 'Antara Bali',
    about: 'News from Bali',
    url: 'https://bali.antaranews.com/rss/terkini.xml',
    fits: /\bbali\b/i,
  },
  {
    name: 'Antara English',
    about: 'Indonesian news in English',
    url: 'https://en.antaranews.com/rss/news.xml',
    fits: /indonesian news in english/i,
  },
  {
    name: 'BleepingComputer',
    about: 'Security problems and leaks',
    url: 'https://www.bleepingcomputer.com/feed/',
    fits: /security|keamanan|hack/i,
  },
  { name: 'NASA', about: 'Space', url: 'https://www.nasa.gov/feed/', fits: /space|nasa|astronom/i },
]

// Products worth matching. Only the ones that show up in your own gear and services are used, and it is
// done by comparing words, not by the AI, so a warning is never made up or missed by a small model.
const PRODUCTS = [
  'Nextcloud',
  'Synology',
  'Laravel',
  'Filament',
  'Ubuntu',
  'Windows',
  'macOS',
  'iPhone',
  'iOS',
  'Android',
  'Cloudflare',
  'Docker',
  'Traefik',
  'Portainer',
  'Apache',
  'nginx',
  'PHP',
  'MySQL',
  'MariaDB',
  'PostgreSQL',
  'Redis',
  'WordPress',
  'Snipe-IT',
  'Hostinger',
  'Rumahweb',
  'IDCloudHost',
  'GitHub',
  'GitLab',
  'Obsidian',
  'Ollama',
  'Steam',
  'Sunshine',
  'Jellyfin',
  'Plex',
  'Immich',
  'Vaultwarden',
  'Bitwarden',
  'Tailscale',
  'ZeroTier',
  'WireGuard',
  'TP-Link',
  'FiberHome',
  'MikroTik',
  'Office',
  'NVIDIA',
  'Minecraft',
  'Proxmox',
  'TrueNAS',
  'Grafana',
  'cPanel',
]
const ALSO: Record<string, RegExp> = {
  'TP-Link': /\bdeco\b/i,
  macOS: /\bmac(book| ?os| laptop| mini)?\b/i,
  Office: /\boffice \d/i,
}
const word = (p: string) =>
  new RegExp(
    `(^|[^\\p{L}\\p{N}])${p.replace(/\./g, '\\.')}($|[^\\p{L}\\p{N}])`,
    /^[a-z]*[A-Z]{2,}$|^(Office|Windows|Steam|Sunshine|Traefik)$/.test(p) ? 'u' : 'iu',
  )
export const mine = computed(() => {
  const all = [...gear.value, ...services.value]
    .filter(isHere)
    .map(x => [x.name, x.what, x.kind, ...Object.values(x.spec || {})].filter(v => typeof v === 'string').join(' '))
    .join(' \n ')
  return PRODUCTS.filter(p => word(p).test(all) || ALSO[p]?.test(all)).map(name => ({ name, find: word(name) }))
})
const DANGER =
  /\b(CVE-\d|vulnerabilit|exploit|zero[- ]?day|security (flaw|bug|fix|update|patch|hole)|breach|ransomware|malware|backdoor|hacked|kerentanan|celah keamanan|kebocoran|peretas|diretas)/i
/** What you use that this is about, and whether it is a warning. */
export const touches = (n: News) => {
  const name = mine.value.find(p => p.find.test(n.title))?.name || ''
  return { name, danger: !!name && DANGER.test(`${n.title} ${n.text}`) }
}
/** Worth your time: a warning about something you use, or what the AI says fits you. */
export const forYou = (n: News) => n.score > 0 || !!touches(n).name
