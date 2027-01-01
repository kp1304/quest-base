// What a service is for, in plain words, and which group it belongs to.
// Known programs are listed here. What you write yourself always wins.
import type { Item } from './model'

export const GROUPS: Record<string, { name: string; about: string }> = {
  apps: { name: 'Websites and apps', about: 'What you and others open and use.' },
  ai: { name: 'AI', about: 'Models and tools that run on your own machines.' },
  fun: { name: 'Games and media', about: 'Play, stream and watch.' },
  jobs: { name: 'Scheduled jobs', about: 'Backups, syncs and scripts that run by themselves.' },
  data: { name: 'Databases', about: 'Where the apps keep their data. If one stops, its app stops too.' },
  net: { name: 'Network and access', about: 'How you and your visitors reach everything.' },
  system: { name: 'Behind the scenes', about: 'Keeps the machines themselves running.' },
}
const KNOWN: [RegExp, string, string][] = [
  [/nextcloud|owncloud/, 'apps', 'Your own cloud: files, calendar and contacts'],
  [/immich|photoprism/, 'apps', 'Photo library'],
  [/vaultwarden|bitwarden/, 'apps', 'Password manager'],
  [/snipe-?it/, 'apps', 'Asset management'],
  [/quest-(web|php|base)/, 'apps', 'This dashboard'],
  [/quest-update/, 'jobs', 'Updates this dashboard'],
  [/quest-helper/, 'system', 'Reports this machine to this dashboard'],
  [/home-?assistant/, 'apps', 'Smart home control'],
  [/paperless/, 'apps', 'Document archive'],
  [/gitea|forgejo|gitlab/, 'apps', 'Code hosting'],
  [/wordpress/, 'apps', 'WordPress website'],
  [/n8n/, 'jobs', 'Automations between apps'],
  [/uptime-?kuma/, 'system', 'Checks whether your sites are up'],
  [/beszel/, 'system', 'Watches how your machines are doing'],
  [/grafana/, 'system', 'Charts about your machines'],
  [/prometheus|node-?exporter|cadvisor/, 'system', 'Collects numbers about your machines'],
  [/portainer|dockge/, 'system', 'Manages containers in the browser'],
  [/watchtower/, 'system', 'Updates containers by itself'],
  [/open-?webui/, 'ai', 'Chat page for your own AI'],
  [/ollama/, 'ai', 'Runs AI models on this machine'],
  [/comfyui|stable-?diffusion/, 'ai', 'Makes images with AI'],
  [/jellyfin|plex|emby/, 'fun', 'Films and series'],
  [/navidrome/, 'fun', 'Music'],
  [/sunshine/, 'fun', 'Streams this screen to another device'],
  [/steam/, 'fun', 'Games'],
  [/minecraft|valheim|palworld|terraria/, 'fun', 'Game server'],
  [/cloudflared/, 'net', 'Cloudflare Tunnel: makes your sites reachable without opening the router'],
  [/zerotier/, 'net', 'ZeroTier: private network between your devices'],
  [/tailscale/, 'net', 'Tailscale: private network between your devices'],
  [/wireguard|wg-easy|wg-quick|openvpn/, 'net', 'VPN into your network'],
  [/traefik|nginx-?proxy|npm-app/, 'net', 'Sends each web address to the right app'],
  [/caddy|haproxy/, 'net', 'Sends each web address to the right app'],
  [/pi-?hole|adguard/, 'net', 'Blocks ads for the whole network'],
  [/\bsshd?\b/, 'net', 'Lets you log in from another device'],
  [/smbd|samba|nmbd/, 'net', 'Shared folders for the network'],
  [/phpmyadmin|adminer|pgadmin/, 'data', 'Manages databases in the browser'],
  [/mariadb|mysql/, 'data', 'Database (MySQL)'],
  [/postgres/, 'data', 'Database (PostgreSQL)'],
  [/mongo/, 'data', 'Database (MongoDB)'],
  [/redis|valkey|memcached/, 'data', 'Fast memory for apps'],
  [/apache2?|httpd|nginx/, 'apps', 'Web server: serves the websites on this machine'],
  [/laragon/, 'apps', 'Local web development'],
  [/php.*fpm/, 'apps', 'Runs PHP for the websites'],
  [/artisan/, 'jobs', 'Background work of a Laravel app'],
  [/backup|restic|borg|rclone|rsync|sync/, 'jobs', 'Backup or sync'],
  [/certbot|acme/, 'jobs', 'Renews the HTTPS certificates'],
]
const BY_KIND: Record<string, string> = {
  website: 'apps',
  container: 'apps',
  cron: 'jobs',
  game: 'fun',
  system: 'system',
}
const find = (s = '') => KNOWN.find(k => k[0].test(s.toLowerCase()))

export const guess = (v: { name: string; kind: string; image?: string }) => {
  // The image says what a container is, even when it is only named "db". The name then says whose it is.
  const image = (v.image || '').replace(/[:@].*$/, '')
  const k = find(image) || find(v.name)
  const owner =
    k?.[1] === 'data' && find(image)
      ? /^(.+?)[-_](?:db|database|mysql|mariadb|postgres(?:ql)?|redis|cache)(?:[-_]\d+)?$/i.exec(v.name)?.[1]
      : ''
  return {
    group: v.kind === 'cron' ? 'jobs' : k?.[1] || BY_KIND[v.kind] || 'system',
    what: k ? (owner ? `${k[2]} for ${owner}` : k[2]) : '',
  }
}
export const groupOf = (v: Item): string => (GROUPS[v.group] ? v.group : guess(v as any).group)
export const purposeOf = (v: Item): string => v.what || guess(v as any).what

/** "8080, 127.0.0.1:5432" as addresses somebody can use, most open first. */
export const addressesOf = (v: Item, machine?: { addr?: string; name?: string }) => {
  const web = v.url ? [v.url.replace(/^https?:\/\//, '').replace(/\/$/, '')] : []
  const ports = String(v.ports || '')
    .split(/,\s*/)
    .filter(Boolean)
  return [
    ...web,
    ...ports
      .filter(p => !p.includes(':'))
      .map(p => `${machine?.addr || machine?.name || 'port '}${machine?.addr || machine?.name ? ':' : ''}${p}`),
    ...ports.filter(p => p.includes(':')).map(p => `port ${p.split(':')[1]} (that machine only)`),
  ]
}
/** "0 2 * * *" in words, for the common ones. Anything else stays as it was. */
export const schedule = (s = '') => {
  const word: Record<string, string> = {
    '@reboot': 'At every start',
    '@hourly': 'Every hour',
    '@daily': 'Every day',
    '@midnight': 'Every day at 00:00',
    '@weekly': 'Every week',
    '@monthly': 'Every month',
    '@yearly': 'Every year',
  }
  if (word[s]) return word[s]
  const f = s.trim().split(/\s+/)
  const num = (x: string) => /^\d+$/.test(x)
  if (f.length !== 5) return s
  const [m, h, d, mo, w] = f
  const step = (x: string) => /^\*\/(\d+)$/.exec(x)?.[1]
  const every = d === '*' && mo === '*'
  if (every && w === '*' && h === '*') {
    if (m === '*') return 'Every minute'
    if (step(m)) return `Every ${step(m)} minutes`
    if (num(m)) return `Every hour at :${m.padStart(2, '0')}`
  }
  if (every && w === '*' && num(m) && step(h)) return `Every ${step(h)} hours`
  if (!num(m) || !num(h) || mo !== '*') return s
  const at = `at ${h.padStart(2, '0')}:${m.padStart(2, '0')}`
  const days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
  if (d === '*' && w === '*') return `Every day ${at}`
  if (d === '*' && /^[0-7]$/.test(w)) return `Every ${days[+w]} ${at}`
  return w === '*' && num(d) ? `Every month on day ${d}, ${at}` : s
}
