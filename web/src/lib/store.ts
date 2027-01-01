// All data, and every way to change it. The page works in three places: on the homelab server
// (api.php), as a claude.ai artifact, and as a plain file that keeps its data in the browser.
import type { Edit, Entry } from './ai'
import type { Item, Items, Lamp, Row } from './model'
import { computed, reactive, toRaw } from 'vue'
import { toast } from 'vue-sonner'
import { prompt, readAnswer, SCHEMA, toEdits } from './ai'
import { api } from './api'
import {
  addMonths,
  areaOf,
  AREAS,
  clean,
  dateOf,
  endOf,
  endText,
  finish,
  hash,
  isAuto,
  isDone,
  isTermed,
  LINES,
  nudgeOf,
  PUB,
  SERVICE_KINDS,
  SIDED,
  stateOf,
  today,
  TYPES,
  when,
} from './model'
import { followNextcloud } from './contacts'
import { canPasskey } from './passkeys'
import { rememberPhone } from './phone'
import { keepPush } from './push'
import { area, onSide, panelOpen, route } from './route'
import { readScan, scanEdits } from './scans'
import { closeDialog, openDialog, ui } from './ui'

export interface Helper {
  host: string
  models: string[]
  seen: number
  version: number
  paired: number
  online: boolean
  hold?: string
}
/** A phone that may report about itself: an iPhone through a shortcut, an Android phone through Termux. */
export interface Phone {
  host: string
  seen: number
  termux: number
  asked: number
}
export interface Job {
  id: number
  host: string
  label: string
  status: string
}
export interface ModelGroup {
  label: string
  models: { value: string; name: string }[]
}

const LS = 'quest-base-v1'
export const HELPER_VERSION = 18
export const app = reactive({
  mode: '' as '' | 'server' | 'claude' | 'browser',
  ready: false,
  problem: '',
  signedOut: false,
  hasPasskeys: false,
  passkeys: -1,
  items: {} as Items,
  helpers: [] as Helper[],
  phones: [] as Phone[],
  sick: [] as { id: string; name: string; state: string }[],
  standby: null as null | { good: number; error: string },
  jobs: [] as Job[],
  review: null as { id: number; label: string; message: string; entries: Entry[] } | null,
  models: [] as ModelGroup[],
  model: '',
  noModel: 'No AI computer connected',
  busy: false,
  followed: 0,
})
let db: any = null
let sample: any = null
let pend = 0
let rev = 0
let late: Items | null = null
let chain: Promise<any> = Promise.resolve()
let asking = false
let joining = 0
let undo: Edit[] | null = null

/* reading */
const rows = (t: string): Row[] =>
  Object.entries(app.items)
    .filter(([, v]) => v.t === t)
    .map(([id, v]) => ({ id, ...v }) as Row)
export const gear = computed(() => rows('asset'))
export const services = computed(() =>
  rows('service').sort(
    (a, b) => SERVICE_KINDS.indexOf(a.kind) - SERVICE_KINDS.indexOf(b.kind) || a.name.localeCompare(b.name),
  ),
)
export const keys = computed(() => rows('key'))
export const quests = computed(() =>
  rows('quest').sort((a, b) => +isDone(a) - +isDone(b) || (a.due || '9').localeCompare(b.due || '9')),
)
export const upkeep = computed(() =>
  rows('upkeep')
    .filter(u => !u.closed)
    .sort((a, b) => (a.due || '9').localeCompare(b.due || '9')),
)
export const places = computed(() => rows('place'))
export const rules = computed(() => rows('app'))
export const scans = computed(() =>
  rows('scan').filter(x => {
    try {
      return !!readScan(toRaw(x).data)
    } catch {
      return false
    }
  }),
)
/** Licences, domains and rented servers, the ones that run out first on top. */
export const licences = computed(() =>
  gear.value
    .filter(isTermed)
    .sort((a, b) =>
      (endOf(a) || (a.term === 'perpetual' ? '9999' : '999')).localeCompare(
        endOf(b) || (b.term === 'perpetual' ? '9999' : '999'),
      ),
    ),
)
/** Everything with a date in the next 30 days or already past it, soonest first. */
export const dated = computed(() =>
  [...upkeep.value, ...licences.value, ...keys.value.filter(k => k.every)].sort((a, b) =>
    (dateOf(a) || '9').localeCompare(dateOf(b) || '9'),
  ),
)
export const coming = computed(() => dated.value.filter(x => ['late', 'soon'].includes(stateOf(x))))
export const comingText = (id: string) => {
  const x = coming.value.find(y => y.id === id || y.asset === id)
  return !x ? '' : x.t === 'asset' ? endText(x) : when(dateOf(x))
}
export const lampOf = (id: string): Lamp => {
  const s = [
    ...upkeep.value.filter(u => u.asset === id),
    ...keys.value.filter(k => k.asset === id),
    ...(app.items[id] ? [app.items[id]] : []),
  ].map(stateOf)
  return (['late', 'soon', 'ask'] as Lamp[]).find(x => s.includes(x)) || 'ok'
}
export const nameOf = (id?: string) => (id && app.items[id]?.t === 'asset' && app.items[id].name) || ''
export const linkedTo = (id: string) => TYPES.flatMap(rows).filter(x => x.asset === id && !x.closed)

/* personal and work */
export const sideOf = (x?: Item) => areaOf(x, app.items)
export const isHere = (x: Item) => onSide(sideOf(x))
/** A computer that reports, by its name: it is on the side of the gear it belongs to. */
export const hostHere = (host: string) => {
  const g = gear.value.find(x => x.host === host)
  return g ? isHere(g) : onSide('')
}
export const trackerHere = (t: { asset?: string }) => onSide(sideOf(app.items[t.asset || '']))
/** Late things on the other side, so changing sides never hides something that has run out. */
export const lateElsewhere = computed(() => dated.value.filter(x => stateOf(x) === 'late' && !isHere(x)).length)
const current = (x: Row) => !x.closed && !(x.t === 'quest' && isDone(x)) && x.state !== 'gone'
export const sortable = computed(() => SIDED.flatMap(rows).filter(current))
export const unsorted = computed(() => sortable.value.filter(x => !sideOf(x)))
export const putOn = (ids: string[], side: string) =>
  change(
    ids.map((id): Edit => [id, { ...app.items[id], area: side }]),
    `${ids.length > 1 ? `${ids.length} things are` : `${app.items[ids[0]].name} is`} now under ${AREAS[side]}.`,
  )

/** The items of the side you are on. The AI only gets to see these. */
const here = (): Items => Object.fromEntries(Object.entries(app.items).filter(([, v]) => isHere(v)))

/* telling */
export const say = (message: string, list: string[] = [], canUndo = false) =>
  toast(message, {
    description: list.join('\n') || undefined,
    duration: list.length || message.length > 90 ? 20000 : 6000,
    action: canUndo ? { label: 'Undo', onClick: undoLast } : undefined,
  })
/** Like say, for things that are not items and know how to undo themselves. */
export const sayUndo = (message: string, back?: () => void) =>
  toast(message, { duration: 10000, action: back ? { label: 'Undo', onClick: back } : undefined })
export const fail = (x: any) => {
  // This page is older than the server, so it may not understand an answer. Reloading solves that.
  if (newer && x instanceof TypeError) return void console.warn(x)
  toast.error(x?.message || String(x))
}

/* updates: a page that stays open keeps running the old version, so it loads the new one by itself, */
/* or asks first when that could lose something */
let newer = 0
let told = false
const typed = new Set<HTMLInputElement | HTMLTextAreaElement>()
addEventListener(
  'input',
  e => {
    const x = e.target
    if (
      x instanceof HTMLTextAreaElement ||
      (x instanceof HTMLInputElement && !/^(checkbox|radio|range|date)$/.test(x.type))
    )
      typed.add(x)
  },
  true,
)
const unsaved = () =>
  !!ui.dialog ||
  panelOpen() ||
  pend > 0 ||
  [...typed].some(x => x.isConnected && x.value) ||
  !dispatchEvent(new Event('beforeunload', { cancelable: true }))
api.onNewer = version => {
  newer = version
  let tried = true // once by itself, so it can never go round in circles
  try {
    tried = sessionStorage.getItem('v') === String(version)
  } catch {}
  if (!tried && !unsaved()) {
    try {
      sessionStorage.setItem('v', String(version))
    } catch {}
    return location.reload()
  }
  if (told) return
  told = true
  toast('Quest base was updated', {
    id: 'newer',
    description: 'Reload to use the new version. Finish what you are typing first.',
    duration: Infinity,
    action: { label: 'Reload', onClick: () => location.reload() },
  })
}

/* writing: one document per item */
const write = (id: string, v: Item | null) => {
  if (v) app.items[id] = v
  else delete app.items[id]
  rev++
  const failed = (e: any) => fail('That change did not save: ' + (e.message || e.code))
  if (app.mode === 'server') {
    pend++
    chain = chain
      .then(() => api({ id, data: v }))
      .catch(failed)
      .finally(() => pend--)
  } else if (app.mode === 'browser') {
    try {
      localStorage.setItem(LS, JSON.stringify(app.items))
    } catch {
      fail('This browser is blocking storage, so changes will be lost on reload.')
    }
  } else if (db) {
    pend++
    chain = chain
      .then(() => (v ? db.doc('items/' + id).set(JSON.parse(JSON.stringify(v))) : db.doc('items/' + id).delete()))
      .catch(failed)
      .finally(() => {
        if (!--pend && late) {
          app.items = late
          late = null
        }
      })
  }
}
export const change = (edits: Edit[], message = '', list: string[] = []) => {
  if (!app.ready) return say('Still loading your items. Try again in a moment.')
  undo = edits
    .map(([id]): Edit => [id, app.items[id] ? structuredClone(JSON.parse(JSON.stringify(app.items[id]))) : null])
    .reverse()
  edits.forEach(([id, v]) => write(id, v))
  if (message) say(message, list, true)
}
const undoLast = () => {
  const u = undo
  undo = null
  u?.forEach(([i, v]) => write(i, v))
  if (u) say('Undone.')
}

/** Finishes an item, or reopens a finished one. */
export const toggleDone = (id: string) => {
  const v = app.items[id]
  if (!v) return
  if ((v.t === 'quest' && isDone(v)) || v.closed)
    return change([[id, { ...v, done: '', closed: '' }]], `Reopened ${v.name}.`)
  const n = finish(v)
  change(
    [[id, n]],
    v.t === 'quest'
      ? `${LINES[v.line]} complete: ${v.name}`
      : `${v.name} done.${n.closed ? '' : ' Next: ' + n.due + '.'}`,
  )
}
export const putOff = (id: string) => {
  const v = app.items[id]
  const n = nudgeOf(v)
  if (n)
    change(
      [[id, { ...v, later: n.key }]],
      n.left > 1 ? `You will hear about ${v.name} again before it ends.` : `Put away. ${v.name} stays under Upkeep.`,
    )
}
/** Renewed: it now runs for one more period. A reminder is simply done. */
export const renew = (id: string) => {
  if (app.items[id]?.t === 'upkeep') return toggleDone(id)
  const v = app.items[id]
  const expires = addMonths(endOf(v) || today(), v.every)
  change([[id, { ...v, expires }]], `${v.name} now runs until ${expires}.`)
}
/** SSH keys nobody is reminded about, and a yearly reminder for all of them in one go. */
export const quietKeys = computed(() => keys.value.filter(k => !k.every && isHere(k)))
export const remindKeys = () =>
  change(
    quietKeys.value.map(({ id, ...k }): Edit => [id, { ...k, made: k.made || today(), every: 12 } as any]),
    'You will be reminded once a year.',
  )
export const checkKey = (id: string) => {
  const v = app.items[id]
  const n = { ...v, made: today() }
  change([[id, n]], `${v.name} is checked. Next: ${dateOf(n)}.`)
}
/** Renewal reminders from before, whose date belongs on the domain, licence or server itself. */
export const movable = computed(() => {
  const seen = new Set<string>()
  return upkeep.value.filter(u => {
    const a = app.items[u.asset]
    return (
      u.kind === 'renewal' &&
      a?.t === 'asset' &&
      ['domain', 'license', 'server'].includes(a.kind) &&
      !a.term &&
      !a.expires &&
      !seen.has(u.asset) &&
      !!seen.add(u.asset)
    )
  })
})
export const moveRenewals = () =>
  change(
    movable.value.flatMap((u): Edit[] => {
      const a = app.items[u.asset]
      return [
        [
          u.asset,
          clean(
            'asset',
            { term: 'manual', expires: u.due, every: u.every, note: [a.note, u.note].filter(Boolean).join('\n') },
            a,
          ),
        ],
        [u.id, null],
      ]
    }),
    'Moved the dates onto the items themselves.',
  )
export const tickStep = (id: string, i: number, done: boolean) => {
  const v = app.items[id]
  const steps = v.steps.map((s: any, n: number) => (n === i ? { ...s, d: done } : s))
  change([[id, { ...v, steps }]], done ? `Step done: ${steps[i].n}.` : 'Step reopened.')
}
export const removeItem = (id: string) => {
  const v = app.items[id]
  const ed: Edit[] = [[id, null]]
  if (!v) return
  if (v.t === 'asset') {
    for (const { id: i, ...u } of linkedTo(id).concat(rows('upkeep').filter(x => x.asset === id && x.closed)))
      ed.push([i, { ...u, asset: '' } as any])
    if (app.mode === 'server' && isAuto(v.host)) api({ op: 'phone_off', host: v.host }).catch(() => {})
  }
  change(ed, `Deleted ${v.name}.`)
}
export const saveItem = (id: string, type: string, fields: any, isNew: boolean) => {
  const n = clean(type, fields, app.items[id] || {})
  if (fields.thisPhone) rememberPhone(id)
  change([[id, n]], `${isNew ? 'Added' : 'Saved'} ${n.name}.`)
}

/* backup */
export const backup = () => JSON.stringify(app.items)
export const restore = (text: string) => {
  const j = JSON.parse(text)
  const ed = Object.entries<any>(j)
    .filter(([i, v]) => /^[\w-]{1,60}$/.test(i) && TYPES.includes(v?.t))
    .map(([i, v]): Edit => [i, clean(v.t, v)])
  if (!ed.length) throw new Error('empty')
  change(ed, `Loaded ${ed.length} items.`)
}

/* the AI */
export const chooseModel = (v: string) => {
  app.model = v
  try {
    localStorage.setItem(LS + '-model', v)
  } catch {}
}
const setModels = (g: ModelGroup[], empty: string) => {
  const all = g.flatMap(x => x.models.map(m => m.value))
  let want = app.model
  if (!want)
    try {
      want = localStorage.getItem(LS + '-model') || ''
    } catch {}
  app.models = g
  app.noModel = empty
  app.model = all.includes(want) ? want : all[0] || ''
}
/* What the AI proposes waits until somebody has checked it. On the server it stays in the job, so
   closing the page loses nothing. Elsewhere it has the id -1 and lasts until the page is closed. */
const LOCAL = -1
const seen = new Set<number>()
const showLocal = (res: any, label: string) => {
  const r = readAnswer(res, app.items, area.value)
  if (!r.entries.length) return say(r.message)
  app.jobs = [{ id: LOCAL, host: '', label, status: 'done' }]
  app.review = { id: LOCAL, label, ...r }
  openDialog('review')
}
export const openReview = async (j: Job, asked = true) => {
  if (j.id === LOCAL) return openDialog('review')
  try {
    const a = await api({ op: 'answer', id: j.id })
    if (a.gone) {
      app.jobs = app.jobs.filter(x => x.id !== j.id)
      return
    }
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
      app.jobs = app.jobs.filter(x => x.id !== j.id)
      return
    }
    if (!asked && (ui.dialog || panelOpen())) return
    app.review = { id: j.id, label: j.label, ...r }
    openDialog('review')
  } catch (x) {
    if (asked) fail(x)
    else seen.delete(j.id)
  }
}
const reviewDone = (id: number) => {
  app.jobs = app.jobs.filter(x => x.id !== id)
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
/** Sends what somebody typed. Returns true when the text can be cleared. */
export const tellAi = async (text: string): Promise<boolean> => {
  if (/PRIVATE KEY/.test(text)) {
    fail('That was a private key. It was not saved or sent anywhere. Paste the .pub line instead.')
    return true
  }
  const pk = PUB.exec(text)
  if (pk) {
    change(
      [['k-' + hash(pk[1] + ' ' + pk[2]), clean('key', { name: pk[3] || pk[1], pub: text })]],
      'Saved that public key under SSH keys.',
    )
    return true
  }
  app.busy = true
  try {
    if (app.mode === 'server') {
      const [host, ...m] = app.model.split('|')
      if (!host) throw new Error('Connect a computer that runs Ollama first. You can still add things by hand.')
      await api({ op: 'ask', host, model: m.join('|'), label: text, prompt: prompt(text, here()), format: SCHEMA })
      app.jobs.push({ id: 0, host, label: text, status: 'queued' })
      sync().catch(() => {})
    } else if (app.mode === 'claude') {
      if (!sample) throw new Error('Claude is not available in this view. You can still add things by hand.')
      showLocal(await sample.json(prompt(text, here()), { cache: false }), text)
    } else {
      const r = await fetch('http://localhost:11434/api/chat', {
        method: 'POST',
        body: JSON.stringify({
          model: app.model,
          stream: false,
          think: false,
          format: SCHEMA,
          options: { temperature: 0, num_ctx: 16384 },
          messages: [{ role: 'user', content: prompt(text, here()) }],
        }),
      }).catch(() => {
        throw new Error('Could not reach Ollama at localhost:11434. Is it running?')
      })
      const j = await r.json()
      if (!r.ok) throw new Error(j.error || 'Ollama returned an error.')
      showLocal(JSON.parse(j.message.content), text)
    }
    return true
  } catch (x: any) {
    fail(
      x.code === 'rate_limited'
        ? 'Too many requests just now. Wait a minute, then try again.'
        : x.message || 'The AI could not answer. Your text is still in the box.',
    )
    return false
  } finally {
    app.busy = false
  }
}
export const cancelJob = (id: number) => {
  if (app.review?.id === id) reviewDone(id)
  if (id === LOCAL) app.jobs = []
  else api({ op: 'cancel', id }).then(sync).catch(fail)
}

/** The daily look at Nextcloud. When it does not work, the Contacts page says so. */
const followContacts = async (sides: string[]) => {
  for (const s of sides)
    await followNextcloud(s, true).then(
      did => {
        if (did) app.followed++
      },
      () => {
        app.followed++
      },
    )
}

/* connected computers */
export const rescan = (host: string) =>
  api({ op: 'scan', host }).then(() => say(`Asked ${host} to look again. It takes a minute.`), fail)
export const waitForComputer = (since: number) => {
  joining = since
}
export const sync = async () => {
  if (asking) return
  asking = true
  try {
    const j = await api({ op: 'status' })
    if (JSON.stringify(app.helpers) !== JSON.stringify(j.helpers)) app.helpers = j.helpers
    app.phones = j.phones || []
    app.sick = j.sick || []
    app.standby = j.standby || null
    app.passkeys = canPasskey() ? j.passkeys : -1
    setModels(
      app.helpers
        .filter(h => h.models.length)
        .map(h => ({
          label: h.host + (h.online ? '' : ' (offline)'),
          models: h.models.map(m => ({ value: h.host + '|' + m, name: m })),
        })),
      'No AI computer connected',
    )
    if (j.contacts_due?.length) followContacts(j.contacts_due)
    if (joining) {
      const h = app.helpers.find(x => x.online && x.paired >= joining)
      if (h) {
        joining = 0
        if (ui.dialog === 'computer') closeDialog()
        say(`${h.host} is connected. Its first scan is on the way.`)
      }
    }
    for (const x of j.jobs.filter((y: Job) => y.status === 'error')) {
      const a = await api({ op: 'claim', id: x.id })
      if (a.gone) continue
      fail(`${x.host} could not do “${x.label}”: ${a.error}`)
    }
    app.jobs = j.jobs.filter((x: Job) => x.status !== 'error')
    for (const x of app.jobs.filter(y => y.status === 'done' && !seen.has(y.id))) {
      seen.add(x.id)
      await openReview(x, false)
    }
  } finally {
    asking = false
  }
}
export const phoneOf = (v?: any) => (v?.host ? app.phones.find(p => p.host === v.host) : undefined)
/** A new key for one phone in Gear. Its scans go to that phone, so it is never added twice. */
export const connectPhone = async (id: string, termux = false) => {
  const v = app.items[id]
  const j = await api({ op: 'phone_key', host: v.host, termux })
  if (v.host !== j.host) change([[id, { ...v, host: j.host }]])
  app.phones = [...app.phones.filter(x => x.host !== j.host), { host: j.host, seen: 0, termux: +termux, asked: 0 }]
  return j
}
export const disconnectPhone = async (host: string) => {
  await api({ op: 'phone_off', host })
  app.phones = app.phones.filter(x => x.host !== host)
  say('That phone can no longer send updates.')
}
export const scanPhone = async (v: any) => {
  await api({ op: 'phone_scan', host: v.host })
  say(
    `Asked for a new scan. It arrives within a minute while Termux is open on ${v.name}. Otherwise, open Termux there.`,
  )
  sync().catch(() => {})
}
/** Known machines update on their own. A new one waits until somebody says which gear it is. */
const known = new Set<string>()
const inbox = () => {
  for (const x of rows('scan')) {
    try {
      const j = readScan(x.data)
      const a = gear.value.find(v => v.host === String(j.host).toLowerCase())
      if (a) {
        for (const [i, v] of [...scanEdits(app.items, j, a.id), [x.id, null] as Edit]) write(i, v)
        say(`Updated ${a.name} from its latest scan.`)
      } else if (!known.has(x.id)) {
        known.add(x.id)
        toast(`New scan from ${j.host}.`, {
          duration: 20000,
          action: { label: 'Choose gear', onClick: () => openDialog('scan', x.id) },
        })
      }
    } catch {
      write(x.id, null)
    }
  }
}

/* starting */
const pull = async () => {
  const v = rev
  const j = await api()
  if (pend || v !== rev) return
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

export const start = async () => {
  const claude = (window as any).claude
  if (claude?.use) {
    app.mode = 'claude'
    const slow = setTimeout(() => {
      if (!app.ready) app.problem = 'Your items are taking a while. Check your connection, then reload.'
    }, 10000)
    claude.use('sample').then((s: any) => (sample = s))
    db = await claude.use('db')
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
        if (pend) late = n
        else app.items = n
      },
      (e: any) => {
        clearTimeout(slow)
        app.problem = 'Could not load your items: ' + (e.message || e.code)
      },
    )
    return
  }
  try {
    await pull()
    sync().catch(() => {})
    keepPush()
    let tick = 0
    setInterval(() => {
      if (document.hidden || app.mode !== 'server') return
      tick++
      if (app.jobs.some(j => j.status !== 'done') || joining || tick % 10 === 0) sync().catch(() => {})
      if (tick % 5 === 0 && !pend) pull().catch(() => {})
    }, 2000)
  } catch (e: any) {
    if (app.signedOut) return
    if (e.reachable) {
      app.problem = `Could not open your base: ${e.message}. Reload to try again.`
      return
    }
    app.mode = 'browser'
    try {
      app.items = JSON.parse(localStorage.getItem(LS) || '{}')
    } catch {}
    app.ready = true
    const find = () =>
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
    find()
    setInterval(() => {
      if (!document.hidden && !app.model) find()
    }, 15000)
  }
}
export const signOut = async (everywhere = false) => {
  await api({ op: everywhere ? 'logout_all' : 'logout' }).catch(fail)
  location.reload()
}
export { route }
