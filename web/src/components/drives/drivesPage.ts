// What the Drives page knows and does. The page makes it once, and its parts below take it with
// useDrivesPage(), so they all work with the same list. Like a service that is bound for one request.
import { Ban, Copy, Download, Folder as FolderIcon, Star } from '@lucide/vue'
import type { InjectionKey } from 'vue'
import { computed, inject, onMounted, onUnmounted, provide, ref, watch } from 'vue'
import type { Choice } from '@/components/RowMenu.vue'
import { api } from '@/lib/api'
import type { Check, Drive, Folder, Found, Mark, Risk, State } from '@/lib/drives'
import { count, drives, fullName, markOf, placeOf } from '@/lib/drives'
import { downloadUrl } from '@/lib/files'
import { areaOf } from '@/lib/model'
import { onSide } from '@/lib/route'
import { app, copy, fail, gear, say } from '@/lib/store'
import { closeDialog, confirm, ui } from '@/lib/ui'

const make = () => {
  const state = ref<State>()
  const checks = ref<{ checks: Check[]; risk: Risk[] }>()
  const cloud = ref(false)
  // A drive is on the side of its computer, unless you chose one for it.
  const sideOfDrive = (d: Drive) =>
    d.area ||
    areaOf(
      gear.value.find(g => g.host === d.host),
      app.items,
    )
  /** Only what is on the side you are on. */
  const keep = (s: State): State => {
    const l = s.drives.filter(d => onSide(sideOfDrive(d)))
    const ids = l.map(d => d.id)
    return { ...s, drives: l, marks: s.marks.filter(m => ids.includes(m.drive)) }
  }
  const get = async (op = 'drives', more: Record<string, any> = {}) => keep(await drives(op, more))
  const only = () => state.value!.drives.map(d => d.id)
  const byId = computed(() => Object.fromEntries((state.value?.drives || []).map(d => [d.id, d])))
  const nameOf = (id: string) => (byId.value[id] ? fullName(byId.value[id]) : '')

  const bringBack = (id: string) =>
    get('drive_back', { id }).then(s => {
      state.value = s
      say('It is listed again within a day, while it is connected.')
    }, fail)

  /** Counts the copies of everything that matters again. */
  const recheck = () =>
    state.value?.drives.length
      ? api({ op: 'drive_check', only: only() }).then(c => (checks.value = c), fail)
      : (checks.value = undefined)
  const load = async () => {
    state.value = await get()
    await recheck()
  }

  /* Nextcloud reads itself, in turns */
  const reading = ref('')
  const readCloud = async (quiet = false) => {
    if (reading.value) return
    closeDialog()
    reading.value = 'Reading your Nextcloud'
    try {
      for (let run = 0; ;) {
        const r = await api({ op: 'drive_cloud', run })
        if (r.done) break
        run = r.run
        reading.value = `Reading your Nextcloud: ${count(r.folders - r.left, 'folder', 'folders')} done, ${r.left} to go`
      }
      await load()
      if (!quiet) say('Your Nextcloud is on the list.')
    } catch (x) {
      if (!quiet) fail(x)
    } finally {
      reading.value = ''
    }
  }

  /* one drive, folder by folder */
  const at = ref<{ id: string; path: string }>()
  const inside = ref<{ folders: Folder[]; files: Found[] }>()
  const problem = ref('')
  let asked = 0 // opening and searching: only the last answer counts
  const open = async (id: string, path = '') => {
    const mine = ++asked
    text.value = ''
    found.value = undefined
    at.value = { id, path }
    inside.value = undefined
    problem.value = ''
    scrollTo(0, 0)
    try {
      const r = await api({ op: 'drive_open', id, path, only: only() })
      if (mine === asked)
        inside.value = {
          ...r,
          folders: r.folders.sort((a: Folder, b: Folder) => a.path.localeCompare(b.path, undefined, { numeric: true })),
        }
    } catch (x: any) {
      if (mine === asked) problem.value = x.message
    }
  }
  const drive = computed(() => at.value && byId.value[at.value.id])

  /* looking for something */
  const text = ref('')
  const type = ref('')
  const found = ref<{ files: Found[]; folders: Folder[] }>()
  let wait = 0
  watch([text, type], () => {
    clearTimeout(wait)
    if (text.value.trim().length < 2) return void (found.value = undefined)
    wait = window.setTimeout(async () => {
      const mine = ++asked
      try {
        const r = await api({
          op: 'drive_find',
          text: text.value,
          type: type.value,
          drive: at.value?.id || '',
          only: only(),
        })
        if (mine === asked) found.value = r
      } catch (x) {
        fail(x)
      }
    }, 300)
  })

  /* what matters */
  const mark = async (id: string, path: string, level: '' | Mark['level']) => {
    try {
      state.value = await get('drive_mark', { id, path, level })
      await recheck()
    } catch (x) {
      fail(x)
    }
  }
  /** What was said about this folder itself, and what counts for it because of a folder above it. */
  const own = (id: string, path: string) => state.value!.marks.find(m => m.drive === id && m.path === path)?.level
  const level = (id: string, path: string) => markOf(state.value!.marks, id, path)?.level
  const copyText = (s: string) => copy(s, `Copied ${s}`)
  const folderMenu = (id: string, path: string): Choice[] => [
    own(id, path) === 'keep'
      ? { name: 'No longer important', icon: Star, run: () => mark(id, path, '') }
      : { name: 'Important, back it up', icon: Star, run: () => mark(id, path, 'keep') },
    own(id, path) === 'skip'
      ? { name: 'Count it again', icon: Ban, run: () => mark(id, path, '') }
      : { name: 'Does not matter', icon: Ban, run: () => mark(id, path, 'skip') },
    { name: 'Copy where it is', icon: Copy, run: () => copyText(placeOf(byId.value[id], path)) },
  ]
  const fileMenu = (d: Drive, path: string, name: string): Choice[] => [
    ...(d.kind === 'cloud' && !d.host
      ? [{ name: 'Download', icon: Download, href: downloadUrl(placeOf(d, path, name)) }]
      : []),
    { name: 'Copy where it is', icon: Copy, run: () => copyText(placeOf(d, path, name)) },
    { name: 'Show its folder', icon: FolderIcon, run: () => open(d.id, path) },
  ]

  /* what is folded out below the drives. Kept here, so it is still open when you come back from a folder */
  const missing = ref('') // the folder whose missing files are shown
  const moreRisk = ref(false)

  /* changing a drive */
  const editing = ref('')
  const saveDrive = async (v: Record<string, any>) => {
    try {
      state.value = await get('drive_save', { id: editing.value, ...v })
      editing.value = ''
      await recheck()
    } catch (x) {
      fail(x)
    }
  }
  const removeDrive = async () => {
    const id = editing.value
    if (
      await confirm({
        title: `Remove ${nameOf(id)}?`,
        text: 'Its list goes from this page, and it is not listed again by itself. The files on it are not touched.',
        yes: 'Remove',
        danger: true,
      })
    ) {
      editing.value = ''
      at.value = undefined
      get('drive_delete', { id }).then(s => {
        state.value = s
        recheck()
      }, fail)
    }
  }

  const toOverview = () => {
    at.value = undefined
    text.value = ''
  }

  let timer = 0
  onMounted(async () => {
    if (app.mode !== 'server') return
    api({ op: 'nc' }).then(
      c => {
        cloud.value = !!c.base
      },
      () => {},
    )
    await load().catch(fail)
    const old = state.value?.drives.find(d => d.kind === 'cloud' && !d.host)
    if (old && old.listed_at < Date.now() / 1000 - 86400) readCloud(true)
    // A list that arrives while you look, for example after pasting the command.
    timer = window.setInterval(async () => {
      if (document.hidden || !state.value) return
      const s = await get().catch(() => null)
      const sign = (x: State) => x.drives.map(d => d.id + d.listing).join()
      if (!s) return
      const fresh = sign(s) !== sign(state.value)
      const on = s.auto.find(h => !state.value!.auto.includes(h))
      state.value = s
      if (on) {
        if (ui.dialog === 'drive') closeDialog()
        say(`${on} now lists its drives by itself. The first ones show up here in a few minutes.`)
      }
      if (fresh) {
        if (ui.dialog === 'drive') {
          closeDialog()
          say('The list is here.')
        }
        recheck()
      }
    }, 8000)
  })
  onUnmounted(() => clearInterval(timer))

  return {
    state,
    checks,
    cloud,
    byId,
    nameOf,
    reading,
    readCloud,
    at,
    drive,
    inside,
    problem,
    open,
    toOverview,
    text,
    type,
    found,
    mark,
    own,
    level,
    folderMenu,
    fileMenu,
    missing,
    moreRisk,
    editing,
    saveDrive,
    removeDrive,
    bringBack,
  }
}
const KEY: InjectionKey<ReturnType<typeof make>> = Symbol('drives')
export const startDrivesPage = () => {
  const page = make()
  provide(KEY, page)
  return page
}
export const useDrivesPage = () => inject(KEY)!
