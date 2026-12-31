// The address says what is open: #/gear, #/gear/a-nova, #/gear/a-nova/edit, #/gear/new-asset
import { reactive, readonly } from 'vue'

export const PAGES = ['base', 'quests', 'gear', 'day', 'files', 'homelab', 'upkeep', 'keys', 'contacts', 'drives', 'sort', 'settings'] as const
export type Page = typeof PAGES[number]
export type Mode = 'view' | 'edit' | 'new'
const state = reactive({ page: 'base' as Page, id: '', type: '', mode: 'view' as Mode, filter: 'all' })
let given: Record<string, any> = {}
/** Fields that newItem or openItem filled in beforehand. */
export const preset = () => given

const read = () => {
  const [p, b = '', c = ''] = location.hash.replace(/^#\/?/, '').split('/'), page = p === 'licences' ? 'upkeep' : PAGES.includes(p as Page) ? p as Page : 'base' // licences used to have their own page
  if (page !== state.page) state.filter = 'all'
  const isNew = b.startsWith('new-')
  Object.assign(state, { page, id: isNew ? '' : decodeURIComponent(b), type: isNew ? b.slice(4) : '', mode: isNew ? 'new' : c === 'edit' ? 'edit' : 'view' })
}
const go = (hash: string, replace = false) => { history[replace ? 'replaceState' : 'pushState'](null, '', '#/' + hash); read() }
addEventListener('hashchange', read)
addEventListener('popstate', read)
read()

export const route = readonly(state)
export const goTo = (page: Page, filter = 'all') => { go(page); state.filter = filter; scrollTo(0, 0) }
export const setFilter = (f: string) => { state.filter = f }
export const openItem = (id: string, mode: 'view' | 'edit' = 'view', fill: Record<string, any> = {}) => { given = fill; go(`${state.page}/${encodeURIComponent(id)}${mode === 'edit' ? '/edit' : ''}`, !!state.id || state.mode === 'new') }
/** Opens the same panel, empty or with some fields filled in. */
export const newItem = (type: string, fill: Record<string, any> = {}) => { given = fill; go(`${state.page}/new-${type}`, !!state.id || state.mode === 'new') }
export const closePanel = () => go(state.page, true)
export const panelOpen = () => !!state.id || state.mode === 'new'
