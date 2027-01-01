// News from the sites you follow, and what in it is about things you use. See news.php.
import { computed } from 'vue'
import type { Worker } from '@/components/ModelSelect.vue'
import { dayOf } from './model'
import { gear, isHere, services } from './store'

export interface Feed {
  id: number
  url: string
  name: string
  ok_at: number
  error: string
  has: number
  /** The subject it was found for. */
  topic: string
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
  /** The subject the AI gave it, or nothing. */
  topic: string
  /** 0 when it is known to have no picture. */
  pic: number
}
export interface NewsState {
  feeds: Feed[]
  items: News[]
  likes: string
  words: string[]
  ai: Worker | null
  on: boolean
  waiting: number
  find: boolean
  /** How much of a search for new sites is left to do. */
  left: { words: number; search: number; test: number; ai: number }
  asked: boolean
  block: string
  sites: Found[]
  round: Round
}
/** A round-up of the news by your AI. See newsround.php. */
export interface Round {
  /** 0 when there was none yet. */
  at: number
  stories: Story[]
  /** How far the next one is: '', sort, write or failed. */
  step: string
  asked: boolean
  /** Why it waits: '', away, game or hot. */
  wait: string
}
export interface Story {
  topic: string
  text: string
  items: Source[]
}
export type Source = Pick<News, 'id' | 'title' | 'link' | 'at' | 'read' | 'pic'> & { site: string }
/** A site that was found and tested for you. See newsfind.php. */
export interface Found {
  id: number
  url: string
  name: string
  topic: string
  about: string
}

/** Sites to start with, and the words in "What I like" that they are for. A broad one writes about much more than that. With `section` its items still go under that subject. Each address was checked on 2027-01-01. */
export const IDEAS: { name: string; about: string; url: string; fits: RegExp; broad?: boolean; section?: boolean }[] = [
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
    broad: true,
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
    broad: true,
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
  {
    name: 'Antara',
    about: 'Indonesian news',
    url: 'https://www.antaranews.com/rss/terkini.xml',
    fits: /indonesia/i,
    broad: true,
    section: true,
  },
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
    broad: true,
    section: true,
  },
  {
    name: 'BleepingComputer',
    about: 'Security problems and leaks',
    url: 'https://www.bleepingcomputer.com/feed/',
    fits: /security|keamanan|hack/i,
    broad: true,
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
/** Is this site, from the list above, one that you follow? You may have added it by another address. */
export const isIdea = (f: Feed, i: { name: string; url: string }) =>
  f.name === i.name || f.url.replace(/^http:/, 'https:') === i.url

/**
 * Worth your time: something you use, or what fits "What I like". The AI decides that once it has read an item.
 * Until then your own words do: they are in the item, or the whole site is about one of them.
 */
export const forYouIn = (s?: NewsState) => {
  const words = (s?.words || []).map(w => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
  const named = words.length ? new RegExp(`(^|[^\\p{L}\\p{N}])(${words.join('|')})($|[^\\p{L}\\p{N}])`, 'iu') : null
  const about = new Set(
    s?.feeds.filter(f => IDEAS.some(i => !i.broad && i.fits.test(s.likes) && isIdea(f, i))).map(f => f.id),
  )
  return (n: News) =>
    n.score > 0 || !!touches(n).name || (n.score < 0 && (about.has(n.feed) || !!named?.test(`${n.title} ${n.text}`)))
}

/** "pc hardware in indonesia" becomes "PC hardware in Indonesia". */
export const topicName = (t: string) =>
  t
    .replace(/\b(ai|php|pc|nas|ssh|vpn|css|iot|3d|usa|uk)\b/g, w => w.toUpperCase())
    .replace(/\b(indonesian?|bali|surabaya|jakarta|linux|ubuntu|fedora|debian|windows|steam|docker|laravel)\b/g, w =>
      w.replace(/^./, c => c.toUpperCase()),
    )
    .replace(/^./, c => c.toUpperCase())

/** How well a subject describes a site: words that are in its description, less the ones that are not. */
const likeness = (topic: string, about: string) =>
  topic.split(' ').reduce((n, w) => n + (about.toLowerCase().includes(w) ? 1 : -1), 0)

/**
 * Which of your subjects an item goes under: what the AI says, or one that its title names, or the one that the whole
 * site is about, or one that its text names. Nothing when none of those helps.
 */
export const topicIn = (s?: NewsState) => {
  const words = s?.words || []
  // The longest first, so "ubuntu server" goes before "ubuntu".
  const finds = [...words]
    .sort((a, b) => b.length - a.length)
    .map(w => ({
      w,
      r: new RegExp(`(^|[^\\p{L}\\p{N}])${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}($|[^\\p{L}\\p{N}])`, 'iu'),
    }))
  const named = (t: string) => finds.find(f => f.r.test(t))?.w
  const site = Object.fromEntries(
    (s?.feeds || []).map(f => {
      const i = IDEAS.find(x => (!x.broad || x.section) && isIdea(f, x))
      const fit = i ? words.filter(w => i.fits.test(w)) : []
      const best = fit.sort((a, b) => likeness(b, i!.about) - likeness(a, i!.about))[0]
      return [f.id, best || (words.includes(f.topic) ? f.topic : '')]
    }),
  )
  return (n: News) => (words.includes(n.topic) && n.topic) || named(n.title) || site[n.feed] || named(n.text) || ''
}

/** Some sites write a hundred items a day. Of each day, only the newest few of a site are shown until you open the rest. */
export const PER_DAY = 5
export type Row = { item: News } | { key: string; feed: number; more: number }
export const rows = (list: News[], open: Set<string>): Row[] => {
  const count: Record<string, number> = {}
  const key = (n: News) => `${dayOf(n.at)} ${n.feed}`
  list.forEach(n => {
    count[key(n)] = (count[key(n)] || 0) + 1
  })
  const seen: Record<string, number> = {}
  return list.flatMap((n): Row[] => {
    const k = key(n)
    const at = (seen[k] = (seen[k] || 0) + 1)
    const more = count[k] - PER_DAY
    if (at <= PER_DAY || more < 2 || open.has(k)) return [{ item: n }]
    return at === PER_DAY + 1 ? [{ key: k, feed: n.feed, more }] : []
  })
}
