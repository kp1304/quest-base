// What the AI proposes waits until somebody has checked it. On the server it stays in the job, so closing
// the page loses nothing. Elsewhere it has the id -1 and lasts until the page is closed.
import type { Entry } from '../ai'
import type { Job } from './app'
import { readAnswer, toEdits } from '../ai'
import { api } from '../api'
import { area, panelOpen } from '../route'
import { closeDialog, openDialog, ui } from '../ui'
import { app } from './app'
import { change } from './save'
import { fail, say } from './say'

export const LOCAL = -1
/** Jobs whose answer was already opened by itself, so that happens only once. */
export const opened = new Set<number>()
const forget = (id: number) => {
  app.jobs = app.jobs.filter(x => x.id !== id)
}

export const showLocal = (res: any, label: string) => {
  const r = readAnswer(res, app.items, area.value)
  if (!r.entries.length) return say(r.message)
  app.jobs = [{ id: LOCAL, host: '', label, status: 'done' }]
  app.review = { id: LOCAL, label, ...r }
  openDialog('review')
}
/** With `asked` false the page opens it by itself, and never on top of something that is open. */
export const openReview = async (j: Job, asked = true) => {
  if (j.id === LOCAL) return openDialog('review')
  try {
    const a = await api({ op: 'answer', id: j.id })
    if (a.gone) return forget(j.id)
    let r
    try {
      r = readAnswer(JSON.parse(a.content), app.items, area.value)
    } catch {
      await api({ op: 'claim', id: j.id })
      fail(`The model gave an answer that could not be used for “${j.label}”. Try again, or pick a larger model.`)
      return
    }
    if (!r.entries.length) {
      if (!(await api({ op: 'claim', id: j.id })).gone) say(r.message)
      return forget(j.id)
    }
    if (!asked && (ui.dialog || panelOpen())) return
    app.review = { id: j.id, label: j.label, ...r }
    openDialog('review')
  } catch (x) {
    if (asked) fail(x)
    else opened.delete(j.id)
  }
}
export const reviewDone = (id: number) => {
  forget(id)
  app.review = null
  closeDialog()
}
/** Saves the entries that were kept. Only one page can do this for each answer. */
export const saveReview = async (entries: Entry[]) => {
  const r = app.review
  if (!r) return
  if (r.id !== LOCAL) {
    try {
      if ((await api({ op: 'claim', id: r.id })).gone) {
        reviewDone(r.id)
        return say('This was already saved or discarded on another device.')
      }
    } catch (x) {
      return fail(x)
    }
  }
  reviewDone(r.id)
  const { edits, list } = toEdits(entries, app.items)
  edits.length ? change(edits, 'Saved.', list) : say('Nothing to save.')
}
