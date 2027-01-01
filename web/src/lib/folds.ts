// Which parts of the dashboard are folded. Kept on this device.
import { ref } from 'vue'
import { keep, kept } from './keep'

const KEY = 'quest-folds'
let before: string[] = []
try {
  const v = JSON.parse(kept(KEY) || '[]')
  if (Array.isArray(v)) before = v.filter(x => typeof x === 'string')
} catch {} // not readable: nothing is folded
const folds = ref(before)
export const isFolded = (id?: string) => !!id && folds.value.includes(id)
export const flipFold = (id: string) => {
  folds.value = isFolded(id) ? folds.value.filter(x => x !== id) : [...folds.value, id]
  keep(KEY, JSON.stringify(folds.value))
}
