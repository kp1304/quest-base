// Writes the command that lets your devices reach each other over SSH. The website never runs it
// and never sends it anywhere: somebody has to paste it on the device itself. Everything that goes
// into it is checked here again, because it ends up in a terminal.
import type { Row } from './model'
import { PUB } from './model'

const ADDRESS = /^([a-z_][\w.-]{0,31})@([a-z0-9](?:[a-z0-9.-]{0,200}[a-z0-9])?)(?::(\d{1,5}))?$/i
export const readAddress = (s: any) => {
  const m = ADDRESS.exec(String(s ?? '').trim())
  return m && (!m[3] || (+m[3] > 0 && +m[3] < 65536)) ? { user: m[1], host: m[2], port: +(m[3] || 22) } : null
}
export const sshCommand = (s: string) => { const a = readAddress(s); return a ? `ssh ${a.port === 22 ? '' : `-p ${a.port} `}${a.user}@${a.host}` : '' }
export const canSsh = (v: any) => ['laptop', 'desktop', 'server', 'storage'].includes(v.kind)

/** A short name to type after "ssh", different for every device. */
export const aliases = (all: Row[]) => {
  const out: Record<string, string> = {}, used = new Set<string>()
  for (const g of all.filter(canSsh)) {
    const base = String(g.host || g.name).toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40) || 'device'
    let a = base, n = 2
    while (used.has(a)) a = `${base}-${n++}`
    used.add(a); out[g.id] = a
  }
  return out
}
const safeKey = (pub: string) => { const m = PUB.exec(pub); return m ? `${m[1]} ${m[2]} ${(m[3] || '').replace(/[^\w@.\- ]/g, '')}`.trim() : '' }

export interface SshPlan { keys: string[], targets: { alias: string, address: string }[] }
const hosts = (p: SshPlan) => p.targets.flatMap(t => { const a = readAddress(t.address); return a && /^[a-z0-9-]+$/.test(t.alias) ? [`Host ${t.alias}`, `  HostName ${a.host}`, `  User ${a.user}`, `  Port ${a.port}`] : [] })

export const unixCommand = (p: SshPlan) => {
  const keys = p.keys.map(safeKey).filter(Boolean)
  return `(umask 077; mkdir -p ~/.ssh && cd ~/.ssh || exit; touch authorized_keys config
sed -i.before-quest '/^# quest-base start$/,/^# quest-base end$/d' authorized_keys
[ -z "$(tail -c1 authorized_keys)" ] || echo >> authorized_keys
cat >> authorized_keys <<'QUEST'
${['# quest-base start', ...keys, '# quest-base end'].join('\n')}
QUEST
cat > quest-base.conf <<'QUEST'
${['# Written by Quest base. Changes here are lost the next time.', ...hosts(p)].join('\n')}
QUEST
grep -qx 'Include quest-base.conf' config || { printf 'Include quest-base.conf\\n\\n' | cat - config > config.new && cat config.new > config; rm -f config.new; }
chmod 600 authorized_keys config quest-base.conf; echo 'Done: ${keys.length} key${keys.length === 1 ? '' : 's'} may connect here.')`
}
/** Windows can connect out with this. Connecting into Windows needs its own SSH server, so no keys here. */
export const windowsCommand = (p: SshPlan) => `$d = "$env:USERPROFILE\\.ssh"; New-Item -ItemType Directory -Force $d | Out-Null
[IO.File]::WriteAllText("$d\\quest-base.conf", @'
${['# Written by Quest base. Changes here are lost the next time.', ...hosts(p)].join('\n')}

'@)
$c = "$d\\config"; $t = @(); if (Test-Path $c) { $t = @([IO.File]::ReadAllLines($c)) }
if ($t -notcontains 'Include quest-base.conf') { [IO.File]::WriteAllLines($c, [string[]](@('Include quest-base.conf', '') + $t)) }
'Done.'`
