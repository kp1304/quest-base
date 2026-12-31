// Things on top of the page: the theme, one dialog at a time, and one question at a time.
import { reactive, ref } from 'vue'

export type DialogName = 'add' | 'scan' | 'computer' | 'phone' | 'daily' | 'passkey' | 'ssh' | 'track' | 'watch' | 'place' | 'cloud' | 'review' | 'import' | 'drive'
export const ui = reactive({ dialog: '' as DialogName | '', arg: '' })
export const openDialog = (name: DialogName, arg = '') => { ui.dialog = name; ui.arg = arg }
export const closeDialog = () => { ui.dialog = '' }

export const skin = ref(document.documentElement.dataset.skin || 'neon')
export const setSkin = (v: string) => {
  skin.value = document.documentElement.dataset.skin = v
  document.querySelector<HTMLMetaElement>('[name=theme-color]')?.setAttribute('content', v === 'neon' ? '#1b1632' : '#0c3035')
  try { localStorage.setItem('quest-skin', v) } catch {}
}

/** The side you are on: personal or work. Kept on this device. Pages show it, plus what belongs to both. */
let first = 'personal'
try { first = localStorage.getItem('quest-area') === 'work' ? 'work' : 'personal' } catch {}
export const area = ref(first)
document.documentElement.dataset.area = first
export const setArea = (v: string) => {
  area.value = document.documentElement.dataset.area = v
  try { localStorage.setItem('quest-area', v) } catch {}
}

export interface Question { title: string, text: string, yes: string, danger?: boolean }
export const question = ref<Question & { answer: (ok: boolean) => void } | null>(null)
/** Asks before something that cannot be undone. */
export const confirm = (q: Question) => new Promise<boolean>(answer => {
  question.value = { ...q, answer: ok => { question.value = null; answer(ok) } }
})
