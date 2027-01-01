// Starting. Finds out where the page is running, loads the items, and keeps them up to date.
import type { Items } from '../model'
import { api } from '../api'
import { kept } from '../keep'
import { keepPush } from '../push'
import { closeDialog } from '../ui'
import { app } from './app'
import { useClaude } from './ask'
import { inbox } from './devices'
import { setModels } from './models'
import { IN_BROWSER, saving, useDatabase } from './save'
import { fail } from './say'
import { isJoining, sync } from './sync'

/** Loads the items again. An answer that is older than your last change is thrown away. */
const pull = async () => {
  const before = saving.count
  const j = await api()
  if (saving.waiting || before !== saving.count) return
  const same = app.ready && JSON.stringify(j) === JSON.stringify(app.items)
  app.mode = 'server'
  app.signedOut = false
  if (!same) app.items = j
  app.ready = true
  if (!same) inbox()
}
api.onSignedOut = has => {
  Object.assign(app, { mode: '', ready: false, items: {}, signedOut: true, hasPasskeys: has })
  closeDialog()
}

/* on claude.ai: the database there tells us about every change */
const startClaude = async (claude: any) => {
  app.mode = 'claude'
  const slow = setTimeout(() => {
    if (!app.ready) app.problem = 'Your items are taking a while. Check your connection, then reload.'
  }, 10000)
  claude.use('sample').then(useClaude)
  const db = await claude.use('db')
  useDatabase(db)
  if (!db) {
    clearTimeout(slow)
    app.problem = 'Saved items are not available in this view. Open the page while signed in to claude.ai.'
    return
  }
  db.collection('items').onSnapshot(
    (s: any) => {
      const n: Items = {}
      s.docs.forEach((x: any) => (n[x.id] = { ...x.data() }))
      if (s.metadata?.fromCache && !s.docs.length && !app.ready) return
      clearTimeout(slow)
      app.ready = true
      app.problem = ''
      if (saving.waiting) saving.late = n
      else app.items = n
    },
    (e: any) => {
      clearTimeout(slow)
      app.problem = 'Could not load your items: ' + (e.message || e.code)
    },
  )
}

/* on the server: a look every 2 seconds while something is going on, otherwise much less often */
const startServer = async () => {
  await pull()
  sync().catch(() => {})
  keepPush()
  let tick = 0
  setInterval(() => {
    if (document.hidden || app.mode !== 'server') return
    tick++
    if (app.jobs.some(j => j.status !== 'done') || isJoining() || tick % 10 === 0) sync().catch(() => {})
    if (tick % 5 === 0 && !saving.waiting) pull().catch(() => {})
  }, 2000)
}

/* as a file: the items are in this browser, and the AI is Ollama on this computer */
const findOllama = () =>
  fetch('http://localhost:11434/api/tags')
    .then(x => x.json())
    .then(x =>
      setModels(
        [{ label: 'This computer', models: x.models.map((m: any) => ({ value: m.name, name: m.name })) }].filter(
          g => g.models.length,
        ),
        'Ollama has no models yet',
      ),
    )
    .catch(() => setModels([], 'Ollama is not running'))
const startBrowser = () => {
  app.mode = 'browser'
  try {
    app.items = JSON.parse(kept(IN_BROWSER) || '{}')
  } catch {} // not readable: start empty
  app.ready = true
  findOllama()
  setInterval(() => {
    if (!document.hidden && !app.model) findOllama()
  }, 15000)
}

export const start = async () => {
  const claude = (window as any).claude
  if (claude?.use) return startClaude(claude)
  try {
    await startServer()
  } catch (e: any) {
    if (app.signedOut) return
    // There is a server, but it has a problem. Only without any server is this a page on its own.
    if (e.reachable) app.problem = `Could not open your base: ${e.message}. Reload to try again.`
    else startBrowser()
  }
}
export const signOut = async (everywhere = false) => {
  await api({ op: everywhere ? 'logout_all' : 'logout' }).catch(fail)
  location.reload()
}
