// SSH addresses, and the commands somebody pastes to share keys between their devices.
// The keys themselves travel between the helpers (see ssh_list in lib.php). This page never handles them.
const ADDRESS = /^([a-z_][\w.-]{0,31})@([a-z0-9](?:[a-z0-9.-]{0,200}[a-z0-9])?)(?::(\d{1,5}))?$/i
export const readAddress = (s: any) => {
  const m = ADDRESS.exec(String(s ?? '').trim())
  return m && (!m[3] || (+m[3] > 0 && +m[3] < 65536)) ? { user: m[1], host: m[2], port: +(m[3] || 22) } : null
}
export const sshCommand = (s: string) => { const a = readAddress(s); return a ? `ssh ${a.port === 22 ? '' : `-p ${a.port} `}${a.user}@${a.host}` : '' }
export const canSsh = (v: any) => ['laptop', 'desktop', 'server', 'storage'].includes(v.kind)

export type System = 'linux' | 'mac' | 'windows'
export const systemOf = (os = ''): System => /windows/i.test(os) ? 'windows' : /mac|darwin/i.test(os) ? 'mac' : 'linux'
const onWindows = (what: string) => `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" ${what}`
export const shareCommand = (s: System, on = true) => s === 'windows' ? onWindows(on ? 'ssh-on' : 'ssh-off') : `bash ~/.local/share/quest-helper/quest-helper.sh ssh ${on ? 'on' : 'off'}`
export const serverCommand = (s: System) => s === 'windows' ? onWindows('ssh-server') : s === 'linux' ? 'sudo apt install -y openssh-server' : ''
