// The address says which side you are on and what is open: /personal/gear, /work/gear/a-nova/edit,
// /personal/gear/new-asset. Where the page cannot have addresses of its own, the same goes after a #.
import { reactive, readonly, ref } from 'vue'

export const PAGES = [
  'base',
  'quests',
  'gear',
  'day',
  'news',
  'files',
  'servers',
  'upkeep',
  'keys',
  'contacts',
  'drives',
  'videos',
  'sort',
  'settings',
] as const
export type Page = (typeof PAGES)[number]
export type Mode = 'view' | 'edit' | 'new'
const state = reactive({ page: 'base' as Page, id: '', type: '', mode: 'view' as Mode, filter: 'all' })
let given: Record<string, any> = {}
/** Fields that newItem or openItem filled in beforehand. */
export const preset = () => given

/* the side: personal or work. The last one is remembered on this device. */
const SIDES = ['personal', 'work']
let last = 'personal'
try {
  last = localStorage.getItem('quest-area') === 'work' ? 'work' : 'personal'
} catch {}
export const area = ref(last)
/** Is something with this side shown now? What nobody sorted yet is personal, so work never shows it by accident. */
export const onSide = (s: string) => s === 'both' || (s || 'personal') === area.value
const put = (v: string) => {
  area.value = document.documentElement.dataset.area = v
  try {
    localStorage.setItem('quest-area', v)
  } catch {}
}
put(last)

const PATHS =
  !(window as any).claude &&
  /^https?:/.test(location.protocol) &&
  /^\/(index\.html|(personal|works?)(\/.*)?)?$/.test(location.pathname)
/** The address of the server itself, for commands and phones. */
export const SERVER = location.origin + (PATHS ? '' : location.pathname.replace(/\/[^/]*$/, ''))
export const href = (rest: string, side = area.value) => `${PATHS ? '/' : '#/'}${side}/${rest}`
const OLD: Record<string, string> = { licences: 'upkeep', homelab: 'servers' } // names from before

const read = () => {
  const parts = (PATHS && !location.hash.startsWith('#/') ? location.pathname : location.hash.replace(/^#/, ''))
    .replace(/^\//, '')
    .split('/')
  if (parts[0] === 'works') parts[0] = 'work'
  if (SIDES.includes(parts[0])) put(parts.shift()!)
  const [p = '', b = '', c = ''] = parts
  const page = (OLD[p] || (PAGES.includes(p as Page) ? p : 'base')) as Page
  const clean = href([page, ...(page === p || OLD[p] ? [b, c] : [])].filter(Boolean).join('/'))
  if ((PATHS ? location.pathname + location.hash : location.hash) !== clean) history.replaceState(null, '', clean)
  if (page !== state.page) state.filter = 'all'
  const isNew = b.startsWith('new-')
  Object.assign(state, {
    page,
    id: isNew ? '' : decodeURIComponent(b),
    type: isNew ? b.slice(4) : '',
    mode: isNew ? 'new' : c === 'edit' ? 'edit' : 'view',
  })
}
const go = (rest: string, replace = false, side = area.value) => {
  history[replace ? 'replaceState' : 'pushState'](null, '', href(rest, side))
  read()
}
/** To the other side, on the same page. */
export const goSide = (side: string) => {
  if (side !== area.value) {
    const f = state.filter
    go(state.page, false, side)
    state.filter = f
  }
}
/** The same item, on the side it belongs to. */
export const moveTo = (side: string) =>
  go(
    [state.page, encodeURIComponent(state.id), state.mode === 'edit' ? 'edit' : ''].filter(Boolean).join('/'),
    true,
    side,
  )
addEventListener('hashchange', read)
addEventListener('popstate', read)
read()

export const route = readonly(state)
export const goTo = (page: Page, filter = 'all') => {
  go(page)
  state.filter = filter
  scrollTo(0, 0)
}
export const setFilter = (f: string) => {
  state.filter = f
}
export const openItem = (id: string, mode: 'view' | 'edit' = 'view', fill: Record<string, any> = {}) => {
  given = fill
  go(`${state.page}/${encodeURIComponent(id)}${mode === 'edit' ? '/edit' : ''}`, !!state.id || state.mode === 'new')
}
/** Opens the same panel, empty or with some fields filled in. */
export const newItem = (type: string, fill: Record<string, any> = {}) => {
  given = fill
  go(`${state.page}/new-${type}`, !!state.id || state.mode === 'new')
}
export const closePanel = () => go(state.page, true)
export const panelOpen = () => !!state.id || state.mode === 'new'
