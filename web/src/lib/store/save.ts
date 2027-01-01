// Saving. Every change goes through change(), which also remembers how things were, for Undo.
// Each item is saved on its own, as one document, in one of three places (see app.mode).
import type { Edit } from '../ai'
import type { Item, Items } from '../model'
import { api } from '../api'
import { keep } from '../keep'
import { app } from './app'
import { fail, say } from './say'

/** Where the items are in this browser, when there is no server. */
export const IN_BROWSER = 'quest-base-v1'
export const saving = {
  /** Changes that are on their way. Reading must wait for them, or it would put back what was there before. */
  waiting: 0,
  /** Goes up with every change. */
  count: 0,
  /** Items that came in while something was being saved. They are shown when that is done. */
  late: null as Items | null,
}
/** The database of a claude.ai page. */
let db: any = null
export const useDatabase = (d: any) => {
  db = d
}
// Changes are sent one after the other, so a later one can never be overtaken by an earlier one.
let queue: Promise<any> = Promise.resolve()
let undo: Edit[] | null = null

/** Shows a change at once and then saves it. Null removes the item. */
export const write = (id: string, v: Item | null) => {
  if (v) app.items[id] = v
  else delete app.items[id]
  saving.count++
  const failed = (e: any) => fail('That change did not save: ' + (e.message || e.code))
  if (app.mode === 'server') {
    saving.waiting++
    queue = queue
      .then(() => api({ id, data: v }))
      .catch(failed)
      .finally(() => saving.waiting--)
  } else if (app.mode === 'browser') {
    if (!keep(IN_BROWSER, JSON.stringify(app.items)))
      fail('This browser is blocking storage, so changes will be lost on reload.')
  } else if (db) {
    saving.waiting++
    queue = queue
      .then(() => (v ? db.doc('items/' + id).set(JSON.parse(JSON.stringify(v))) : db.doc('items/' + id).delete()))
      .catch(failed)
      .finally(() => {
        if (!--saving.waiting && saving.late) {
          app.items = saving.late
          saving.late = null
        }
      })
  }
}
/** Saves a list of [id, item] and says so, with a button to undo all of it. */
export const change = (edits: Edit[], message = '', list: string[] = []) => {
  if (!app.ready) return say('Still loading your items. Try again in a moment.')
  undo = edits
    .map(([id]): Edit => [id, app.items[id] ? structuredClone(JSON.parse(JSON.stringify(app.items[id]))) : null])
    .reverse()
  edits.forEach(([id, v]) => write(id, v))
  if (message) say(message, list, undoLast)
}
const undoLast = () => {
  const u = undo
  undo = null
  u?.forEach(([i, v]) => write(i, v))
  if (u) say('Undone.')
}
