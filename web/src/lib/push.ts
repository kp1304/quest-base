// Notifications on this device. The server sends them; public/sw.js shows them.
import { api } from './api'

export interface PushState {
  key: string
  on: boolean
  error: string
  devices: number
}
export const canPush = () =>
  isSecureContext && 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window
/** An iPhone or iPad only offers them to a page on the home screen. */
export const needsHome = () =>
  !canPush() &&
  (/iPhone|iPad/.test(navigator.userAgent) || (/Mac/.test(navigator.userAgent) && navigator.maxTouchPoints > 1))

const b64 = (b: ArrayBuffer | null) =>
  btoa(String.fromCharCode(...new Uint8Array(b || new ArrayBuffer(0))))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=/g, '')
const current = async () =>
  (await (await navigator.serviceWorker.getRegistration('/'))?.pushManager.getSubscription()) || null
const tell = (s: PushSubscription): Promise<PushState> =>
  api({
    op: 'push_on',
    endpoint: s.endpoint,
    p256dh: b64(s.getKey('p256dh')),
    auth: b64(s.getKey('auth')),
    tz: Intl.DateTimeFormat().resolvedOptions().timeZone,
  })
/** A new address every time, so one that no longer worked is never used again. */
const subscribe = async (key: string) => {
  await navigator.serviceWorker.register('/sw.js')
  const sw = await navigator.serviceWorker.ready
  await (await sw.pushManager.getSubscription())?.unsubscribe()
  return tell(await sw.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key }))
}

export const pushState = async (): Promise<PushState> =>
  api({ op: 'push', endpoint: (await current())?.endpoint || '' })
export const pushOn = async (key: string) => {
  if ((await Notification.requestPermission()) !== 'granted')
    throw new Error('This browser did not allow notifications. You can change that in its settings for this site.')
  return subscribe(key)
}
export const pushOff = async (): Promise<PushState> => {
  const s = await current()
  const state = await api({ op: 'push_off', endpoint: s?.endpoint || '' })
  await s?.unsubscribe()
  return state
}
export const pushTest = async (): Promise<PushState> =>
  api({ op: 'push_test', endpoint: (await current())?.endpoint || '' })
/** Keeps a device that has them on working: after signing in again, after a new login on the server, or when its address stopped. */
const keep = async () => {
  if (!canPush() || Notification.permission !== 'granted') return
  const mine = await current()
  if (!mine) return
  const s = await pushState()
  s.on && b64(mine.options.applicationServerKey) === s.key ? await tell(mine) : await subscribe(s.key)
}
let kept: Promise<void> | undefined
/** Once per page, also when two places ask. */
export const keepPush = () => (kept ||= keep().catch(() => {}))
