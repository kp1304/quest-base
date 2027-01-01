// The AI models you can choose from, and the one you chose.
import type { ModelGroup } from './app'
import { keep, kept } from '../keep'
import { app } from './app'
import { IN_BROWSER } from './save'

const KEY = IN_BROWSER + '-model'
export const chooseModel = (v: string) => {
  app.model = v
  keep(KEY, v)
}
/** What you chose stays chosen when it is still there. Otherwise the first one is used. */
export const setModels = (groups: ModelGroup[], empty: string) => {
  const all = groups.flatMap(g => g.models.map(m => m.value))
  const want = app.model || kept(KEY)
  app.models = groups
  app.noModel = empty
  app.model = all.includes(want) ? want : all[0] || ''
}
