// Which parts of the dashboard are folded. Kept on this device.
import { ref } from 'vue'

const KEY = 'quest-folds'
let kept: string[] = []
try {
  const v = JSON.parse(localStorage.getItem(KEY) || '[]')
  if (Array.isArray(v)) kept = v.filter(x => typeof x === 'string')
} catch {}
const folds = ref(kept)
export const isFolded = (id?: string) => !!id && folds.value.includes(id)
export const flipFold = (id: string) => {
  folds.value = isFolded(id) ? folds.value.filter(x => x !== id) : [...folds.value, id]
  try {
    localStorage.setItem(KEY, JSON.stringify(folds.value))
  } catch {}
}
