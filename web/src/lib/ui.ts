// Things on top of the page: the theme, one dialog at a time, and one question at a time.
import { computed, reactive, ref, watch } from 'vue'
import { keep, kept } from './keep'
import { area } from './route'

export type DialogName =
  | 'add'
  | 'scan'
  | 'computer'
  | 'phone'
  | 'daily'
  | 'termux'
  | 'passkey'
  | 'ssh'
  | 'renew'
  | 'track'
  | 'watch'
  | 'place'
  | 'cloud'
  | 'review'
  | 'import'
  | 'drive'
  | 'calendar'
export const ui = reactive({ dialog: '' as DialogName | '', arg: '' })
export const openDialog = (name: DialogName, arg = '') => {
  ui.dialog = name
  ui.arg = arg
}
export const closeDialog = () => {
  ui.dialog = ''
}

/** Every theme. Its colours are in theme.css under the same id; `tone` decides how the pictures are drawn. */
export interface Theme {
  id: string
  name: string
  about: string
  tone: 'dark' | 'light'
  bar: string
}
export const THEMES: Theme[] = [
  { id: 'neon', name: 'Neon', about: 'City at night', tone: 'dark', bar: '#1b1632' },
  { id: 'original', name: 'Original', about: 'Warm paper', tone: 'light', bar: '#0c3035' },
  { id: 'winter-night', name: 'Winter night', about: 'Snow after dark', tone: 'dark', bar: '#0a1524' },
  { id: 'winter-morning', name: 'Winter morning', about: 'Snow in the sun', tone: 'light', bar: '#17364f' },
  { id: 'forest', name: 'Forest', about: 'Pines and moss', tone: 'dark', bar: '#0e1a14' },
  { id: 'sakura', name: 'Sakura', about: 'Falling petals', tone: 'light', bar: '#4b2138' },
  { id: 'batik', name: 'Batik', about: 'Sogan brown and indigo', tone: 'dark', bar: '#190f0a' },
]
const known = (id?: string) => THEMES.find(t => t.id === id) || THEMES[0]
/* Personal and work each have a theme of their own, kept on this device. The script in index.html
   picks the same one before the page is drawn, so change these defaults there too. */
export type Side = 'personal' | 'work'
const KEYS: Record<Side, string> = { personal: 'quest-skin', work: 'quest-skin-work' }
const chosen = reactive<Record<Side, string>>({ personal: kept(KEYS.personal), work: kept(KEYS.work) })
/** The theme of each side. Until you choose one for work, it is one that personal does not have. */
export const skins = computed<Record<Side, string>>(() => {
  const personal = known(chosen.personal).id
  return { personal, work: chosen.work ? known(chosen.work).id : personal === 'forest' ? 'neon' : 'forest' }
})
/** The theme you see now. */
export const skin = computed(() => skins.value[area.value as Side])
export const dark = computed(() => known(skin.value).tone === 'dark')
watch(
  skin,
  id => {
    const t = known(id)
    const root = document.documentElement.dataset
    root.skin = t.id
    root.tone = t.tone
    document.querySelector<HTMLMetaElement>('[name=theme-color]')?.setAttribute('content', t.bar)
  },
  { immediate: true, flush: 'sync' },
)
watch(
  () => skins.value.personal === skins.value.work,
  same => {
    document.documentElement.toggleAttribute('data-same', same)
  },
  { immediate: true, flush: 'sync' },
)
export const setSkin = (id: string, side = area.value as Side) => {
  chosen[side] = known(id).id
  keep(KEYS[side], chosen[side])
}

/** How devices and drives are drawn, on this device and for both sides: our own drawings, or a set from icon-sets.js. */
export const ICON_STYLES = [
  { id: 'drawn', name: 'Drawn', by: 'Made for Quest base' },
  { id: 'iconpark', name: 'IconPark', by: 'By ByteDance' },
  { id: 'solar', name: 'Solar', by: 'By 480 Design' },
  { id: 'sticker', name: 'Sticker', by: 'By with icons' },
]
const knownStyle = (id: string) => (ICON_STYLES.some(s => s.id === id) ? id : 'drawn')
export const iconStyle = ref(knownStyle(kept('quest-icons')))
export const setIconStyle = (id: string) => {
  iconStyle.value = knownStyle(id)
  keep('quest-icons', iconStyle.value)
}

export interface Question {
  title: string
  text: string
  yes: string
  danger?: boolean
}
export const question = ref<(Question & { answer: (ok: boolean) => void }) | null>(null)
/** Asks before something that cannot be undone. */
export const confirm = (q: Question) =>
  new Promise<boolean>(answer => {
    question.value = {
      ...q,
      answer: ok => {
        question.value = null
        answer(ok)
      },
    }
  })
