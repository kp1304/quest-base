// What a phone says about itself: what its browser tells this page, an iPhone shortcut, or a scan through Termux.
const IPHONE: Record<string, string> = {
  '12,1': '11',
  '12,3': '11 Pro',
  '12,5': '11 Pro Max',
  '12,8': 'SE (2nd generation)',
  '13,1': '12 mini',
  '13,2': '12',
  '13,3': '12 Pro',
  '13,4': '12 Pro Max',
  '14,2': '13 Pro',
  '14,3': '13 Pro Max',
  '14,4': '13 mini',
  '14,5': '13',
  '14,6': 'SE (3rd generation)',
  '14,7': '14',
  '14,8': '14 Plus',
  '15,2': '14 Pro',
  '15,3': '14 Pro Max',
  '15,4': '15',
  '15,5': '15 Plus',
  '16,1': '15 Pro',
  '16,2': '15 Pro Max',
  '17,1': '16 Pro',
  '17,2': '16 Pro Max',
  '17,3': '16',
  '17,4': '16 Plus',
  '17,5': '16e',
  '18,1': '17 Pro',
  '18,2': '17 Pro Max',
  '18,3': '17',
  '18,4': 'Air',
}
const KEY = 'quest-phone'
export const isPhone = () => /iPhone|iPad|Android/.test(navigator.userAgent)
export const myPhone = () => {
  try {
    return localStorage.getItem(KEY) || ''
  } catch {
    return ''
  }
}
export const rememberPhone = (id: string) => {
  try {
    localStorage.setItem(KEY, id)
  } catch {}
}

/** "iPhone" alone never replaces a model somebody typed, and neither does a code such as SM-S911B: that goes behind it. */
export const phoneSpec = (n: any = {}, old: any = {}) => {
  const o = { ...n }
  const m = /^iPhone(\d+,\d+)$/.exec(o.model || '')
  if (m && IPHONE[m[1]]) o.model = 'iPhone ' + IPHONE[m[1]]
  if (/^(iPhone|iPad)$/.test(o.model || '') && old?.model) delete o.model
  const was = String(old?.model || '')
  if (was && o.code) {
    if (was.toLowerCase().includes(String(o.code).toLowerCase())) delete o.model
    else o.model = `${was} (${o.code})`
  } else if (o.model && was.endsWith(`(${o.model})`)) delete o.model
  delete o.code
  // The browser knows less than a scan does, such as the date of the last security update.
  if (o.os && String(old?.os || '').startsWith(o.os + ',')) delete o.os
  return o
}
export const phoneInfo = async () => {
  const u = navigator.userAgent
  const s: Record<string, string> = {}
  const d = devicePixelRatio || 1
  const v = /Version\/(\d+(?:\.\d+)?)/.exec(u)
  if (!isPhone()) return s
  s.screen = [screen.width, screen.height]
    .map(x => (d % 1 ? Math.round((x * d) / 10) * 10 : x * d))
    .sort((a, b) => a - b)
    .join(' × ')
  if (/iPhone|iPad/.test(u)) {
    s.model = /iPad/.test(u) ? 'iPad' : 'iPhone'
    if (v) s.os = 'iOS ' + v[1]
    return s
  }
  const nav = navigator as any
  const h = await nav.userAgentData?.getHighEntropyValues?.(['model', 'platformVersion']).catch(() => null)
  const a = /Android (\d+(?:\.\d+)*)/.exec(u)
  const ver = h?.platformVersion?.replace(/(\.0)+$/, '') || (a && a[1] !== '10' ? a[1] : '')
  if (h?.model) s.model = h.model
  s.os = 'Android' + (ver ? ' ' + ver : '')
  if (nav.deviceMemory) s.ram = 'About ' + nav.deviceMemory + ' GB'
  return s
}
