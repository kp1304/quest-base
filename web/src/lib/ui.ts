// Things on top of the page: the theme, one dialog at a time, and one question at a time.
import { computed, reactive, ref } from 'vue'

export type DialogName = 'add' | 'scan' | 'computer' | 'phone' | 'daily' | 'passkey' | 'ssh' | 'renew' | 'track' | 'watch' | 'place' | 'cloud' | 'review' | 'import' | 'drive'
export const ui = reactive({ dialog: '' as DialogName | '', arg: '' })
export const openDialog = (name: DialogName, arg = '') => { ui.dialog = name; ui.arg = arg }
export const closeDialog = () => { ui.dialog = '' }

/** Every theme. Its colours are in theme.css under the same id; `tone` decides how the pictures are drawn. */
export interface Theme { id: string, name: string, about: string, tone: 'dark' | 'light', bar: string }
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
export const skin = ref(known(document.documentElement.dataset.skin).id)
export const dark = computed(() => known(skin.value).tone === 'dark')
export const setSkin = (id: string) => {
  const t = known(id), root = document.documentElement.dataset
  skin.value = root.skin = t.id; root.tone = t.tone
  document.querySelector<HTMLMetaElement>('[name=theme-color]')?.setAttribute('content', t.bar)
  try { localStorage.setItem('quest-skin', t.id) } catch {}
}
setSkin(skin.value)

export interface Question { title: string, text: string, yes: string, danger?: boolean }
export const question = ref<Question & { answer: (ok: boolean) => void } | null>(null)
/** Asks before something that cannot be undone. */
export const confirm = (q: Question) => new Promise<boolean>(answer => {
  question.value = { ...q, answer: ok => { question.value = null; answer(ok) } }
})
