<script setup lang="ts">
// What is on every disk, also when it is in a drawer, and which important files have too few copies.
import {
  Ban,
  Check as CheckIcon,
  Copy,
  Download,
  Folder as FolderIcon,
  Ghost,
  HeartPulse,
  Pencil,
  Plus,
  RefreshCw,
  Search as SearchIcon,
  ShieldCheck,
  Star,
  X,
} from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import Art from '@/components/Art.vue'
import AddDriveDialog from '@/components/dialogs/AddDriveDialog.vue'
import DriveCard from '@/components/DriveCard.vue'
import DriveDialog from '@/components/dialogs/DriveDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FileIcon from '@/components/FileIcon.vue'
import PageHeader from '@/components/PageHeader.vue'
import PlaceLine from '@/components/PlaceLine.vue'
import type { Choice } from '@/components/RowMenu.vue'
import RowMenu from '@/components/RowMenu.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import type { Check, Drive, Folder, Found, Mark, Risk, State } from '@/lib/drives'
import { count, drives, fullName, groupsOf, HEALTH, HEALTH_LOOK, healthText, markOf, placeOf } from '@/lib/drives'
import { downloadUrl, sizeText } from '@/lib/files'
import { areaOf, dayOf } from '@/lib/model'
import { onSide } from '@/lib/route'
import { app, fail, gear, hostHere, say } from '@/lib/store'
import { closeDialog, confirm, openDialog, ui } from '@/lib/ui'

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
const keep = (s: State): State => {
  const l = s.drives.filter(d => onSide(sideOfDrive(d)))
  const ids = l.map(d => d.id)
  return { ...s, drives: l, marks: s.marks.filter(m => ids.includes(m.drive)) }
}
const get = async (op = 'drives', more: Record<string, any> = {}) => keep(await drives(op, more))
const only = () => state.value!.drives.map(d => d.id)
const byId = computed(() => Object.fromEntries((state.value?.drives || []).map(d => [d.id, d])))
const groups = computed(() => groupsOf(state.value?.drives || []))
const nameOf = (id: string) => (byId.value[id] ? fullName(byId.value[id]) : '')
const lazy = computed(() =>
  app.helpers.filter(h => hostHere(h.host) && !state.value?.auto.includes(h.host)).map(h => h.host),
)
const bringBack = (id: string) =>
  get('drive_back', { id }).then(s => {
    state.value = s
    say('It is listed again within a day, while it is connected.')
  }, fail)
const last = (p: string) => p.slice(p.lastIndexOf('/') + 1)

const recheck = () =>
  state.value?.drives.length
    ? api({ op: 'drive_check', only: only() }).then(c => (checks.value = c), fail)
    : (checks.value = undefined)
const load = async () => {
  state.value = await get()
  await recheck()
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
let asked = 0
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
const crumbs = computed(() =>
  (at.value?.path || '')
    .split('/')
    .filter(Boolean)
    .map((name, i, a) => ({ name, path: a.slice(0, i + 1).join('/') })),
)

/* looking for something */
const text = ref('')
const type = ref('')
const found = ref<{ files: Found[]; folders: Folder[] }>()
const TYPE_NAMES = [
  ['', 'Every kind'],
  ['photo', 'Photos'],
  ['video', 'Videos'],
  ['document', 'Documents'],
  ['music', 'Music'],
  ['archive', 'Archives'],
]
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
const own = (id: string, path: string) => state.value!.marks.find(m => m.drive === id && m.path === path)?.level
const level = (id: string, path: string) => markOf(state.value!.marks, id, path)?.level
const copyText = (s: string) =>
  navigator.clipboard.writeText(s).then(
    () => say(`Copied ${s}`),
    () => fail('This browser does not allow copying here.'),
  )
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
const RULES: [keyof Check & ('copies' | 'kinds' | 'away'), string, string][] = [
  ['copies', '3 copies', 'in 3 places'],
  ['kinds', '2 kinds of storage', 'on 2 kinds of storage'],
  ['away', '1 away from home', 'away from home'],
]
const missing = ref('')
const moreRisk = ref(false)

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
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Drives" description="What is on every disk, also when it is not plugged in.">
      <Button v-if="state" @click="openDialog('drive')"><Plus />List your drives</Button>
    </PageHeader>
    <EmptyState
      v-if="app.mode !== 'server'"
      art="storage"
      title="This page needs your own server"
      text="It keeps the lists of what is on your drives."
    />
    <p v-else-if="!state" class="text-muted-foreground" role="status">Opening your drives</p>
    <EmptyState
      v-else-if="!state.drives.length"
      art="storage"
      title="Find any file, on any drive"
      text="Turn it on once per computer, and every disk and flash drive you plug in is listed by itself. Your files stay where they are: only names, sizes and dates are kept here."
      ><Button @click="openDialog('drive')"><Plus />List your drives</Button></EmptyState
    >
    <template v-else>
      <div class="flex flex-wrap items-center gap-3">
        <div class="relative min-w-0 flex-1 basis-full sm:basis-64">
          <SearchIcon
            class="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground"
          /><Input
            v-model="text"
            type="search"
            :placeholder="drive ? `Search on ${fullName(drive)}` : 'Search on every drive'"
            :aria-label="drive ? `Search on ${fullName(drive)}` : 'Search on every drive'"
            class="pl-9"
            autocapitalize="none"
            autocorrect="off"
            spellcheck="false"
          />
        </div>
        <div class="w-44 max-sm:w-full">
          <NativeSelect v-model="type" aria-label="Kind of file"
            ><option v-for="[k, l] in TYPE_NAMES" :key="k" :value="k">{{ l }}</option></NativeSelect
          >
        </div>
      </div>
      <p v-if="reading" class="flex items-center gap-2 text-muted-foreground" role="status">
        <RefreshCw class="size-4 animate-spin" />{{ reading }}
      </p>

      <nav v-if="drive" aria-label="Folder" class="-mx-2 flex min-w-0 flex-wrap items-center">
        <Button variant="ghost" class="px-2 text-lg" @click="toOverview">Drives</Button>
        <span aria-hidden="true" class="text-muted-foreground">/</span
        ><Button
          variant="ghost"
          class="px-2 text-lg"
          :aria-current="!at!.path ? 'page' : undefined"
          @click="open(drive.id)"
          >{{ fullName(drive) }}</Button
        >
        <template v-for="c in crumbs" :key="c.path"
          ><span aria-hidden="true" class="text-muted-foreground">/</span
          ><Button
            variant="ghost"
            class="h-auto min-h-9 max-w-full shrink px-2 text-lg whitespace-normal wrap-anywhere"
            :aria-current="c.path === at!.path ? 'page' : undefined"
            @click="open(drive.id, c.path)"
            >{{ c.name }}</Button
          ></template
        >
      </nav>

      <!-- results -->
      <template v-if="found">
        <EmptyState
          v-if="!found.files.length && !found.folders.length"
          art="storage"
          title="Nothing found"
          text="Try fewer or shorter words. Only drives on this page are searched."
        />
        <section v-if="found.folders.length" class="grid gap-2" aria-label="Folders">
          <h2 class="text-sm text-muted-foreground">Folders</h2>
          <div class="fluid-grid gap-3 [--min:20rem]">
            <div
              v-for="f in found.folders"
              :key="f.drive! + f.path"
              class="relative flex items-center gap-3 rounded-lg border bg-card py-2 pr-1 pl-4 hover:bg-accent/40"
            >
              <FolderIcon class="size-6 shrink-0 fill-current text-shelf" />
              <div class="min-w-0 flex-1">
                <button
                  type="button"
                  class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-lg focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                  @click="open(f.drive!, f.path)"
                >
                  {{ f.path }}
                </button>
                <div class="text-sm text-muted-foreground">
                  <PlaceLine :drive="byId[f.drive!]" />{{ count(f.files) }}
                </div>
              </div>
              <RowMenu :label="`More for ${f.path}`" :choices="folderMenu(f.drive!, f.path)" />
            </div>
          </div>
        </section>
        <section v-if="found.files.length" class="grid gap-2" aria-label="Files">
          <h2 class="text-sm text-muted-foreground">
            {{ found.files.length === 200 ? 'The first 200 files' : count(found.files.length) }}
          </h2>
          <div class="divided rounded-lg border bg-card px-2">
            <div
              v-for="f in found.files"
              :key="f.drive! + f.path + '/' + f.name"
              class="flex items-center gap-3 px-2 py-2"
            >
              <span class="[&>svg]:size-6"
                ><Ghost v-if="f.ghost" class="text-muted-foreground" aria-label="Ghost" role="img" /><FileIcon
                  v-else
                  :name="f.name"
                  :class="!byId[f.drive!]?.here && 'text-muted-foreground! [stroke-dasharray:3_2.5]'"
              /></span>
              <div class="min-w-0 flex-1 text-sm text-muted-foreground">
                <p class="text-base text-foreground wrap-anywhere">{{ f.name }}</p>
                <p class="wrap-anywhere">{{ placeOf(byId[f.drive!], f.path!) }}</p>
                <PlaceLine :drive="byId[f.drive!]" />
                <p>
                  {{
                    f.ghost
                      ? 'Ghost: only its name is here'
                      : `${sizeText(f.size)}, ${dayOf(f.at)}, ${f.copies > 1 ? `on ${f.copies} drives` : 'on this drive only'}`
                  }}
                </p>
              </div>
              <RowMenu :label="`More for ${f.name}`" :choices="fileMenu(byId[f.drive!], f.path!, f.name)" />
            </div>
          </div>
        </section>
      </template>

      <!-- one drive -->
      <template v-else-if="drive">
        <div class="flex flex-wrap items-center justify-between gap-3 rounded-lg border bg-card p-4">
          <div class="min-w-0 text-sm text-muted-foreground">
            <PlaceLine :drive="drive" />
            <p class="wrap-anywhere">{{ placeOf(drive, at!.path) }}</p>
            <p v-if="drive.health && !at!.path" class="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1">
              <Badge :variant="HEALTH_LOOK[drive.health.state]"><HeartPulse />{{ HEALTH[drive.health.state] }}</Badge
              >{{ healthText(drive.health) }}{{ drive.here ? '' : `, as of ${dayOf(drive.health.at)}` }}
            </p>
            <p v-if="!drive.here" class="mt-1 flex items-start gap-1.5">
              <Ghost class="mt-0.5 size-4 shrink-0" />These are ghosts: you see their names, and need the drive to open
              them.
            </p>
          </div>
          <div class="flex flex-wrap gap-2">
            <Button
              size="sm"
              :variant="level(drive.id, at!.path) === 'keep' ? 'default' : 'secondary'"
              :aria-pressed="level(drive.id, at!.path) === 'keep'"
              @click="mark(drive.id, at!.path, own(drive.id, at!.path) === 'keep' ? '' : 'keep')"
              ><Star />{{ level(drive.id, at!.path) === 'keep' ? 'Important' : 'Mark as important' }}</Button
            ><Button v-if="!at!.path" size="sm" variant="secondary" @click="editing = drive.id"
              ><Pencil />Edit drive</Button
            ><Button
              v-if="!at!.path && drive.kind === 'cloud' && !drive.host"
              size="sm"
              variant="secondary"
              :disabled="!!reading"
              @click="readCloud()"
              ><RefreshCw />Read again</Button
            >
          </div>
        </div>
        <p v-if="problem" class="text-destructive" role="alert">{{ problem }}</p>
        <p v-else-if="!inside" class="text-muted-foreground" role="status">Opening the folder</p>
        <EmptyState
          v-else-if="!inside.folders.length && !inside.files.length"
          art="storage"
          title="Nothing listed here"
          text="The next list from its computer fills this in."
        />
        <template v-else>
          <section v-if="inside.folders.length" class="grid gap-2" aria-label="Folders">
            <h2 class="text-sm text-muted-foreground">Folders</h2>
            <div class="file-grid">
              <div
                v-for="f in inside.folders"
                :key="f.path"
                class="relative flex min-w-0 items-center gap-3 rounded-xl bg-card py-1.5 pr-1 pl-4 hover:bg-accent"
              >
                <FolderIcon
                  class="size-6 shrink-0"
                  :class="drive.here ? 'fill-current text-shelf' : 'text-muted-foreground [stroke-dasharray:3_2.5]'"
                />
                <div class="min-w-0 flex-1">
                  <button
                    type="button"
                    class="block w-full truncate text-left outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                    :title="last(f.path)"
                    @click="open(drive.id, f.path)"
                  >
                    {{ last(f.path) }}
                  </button>
                  <p class="truncate text-xs text-muted-foreground">{{ count(f.files) }}, {{ sizeText(f.bytes) }}</p>
                </div>
                <Star
                  v-if="level(drive.id, f.path) === 'keep'"
                  class="size-4 shrink-0 fill-current text-primary"
                  role="img"
                  aria-label="Important"
                /><Ban
                  v-if="level(drive.id, f.path) === 'skip'"
                  class="size-4 shrink-0 text-muted-foreground"
                  role="img"
                  aria-label="Does not matter"
                /><RowMenu :label="`More for ${last(f.path)}`" :choices="folderMenu(drive.id, f.path)" />
              </div>
            </div>
          </section>
          <section v-if="inside.files.length" class="grid gap-2" aria-label="Files">
            <h2 class="text-sm text-muted-foreground">Files</h2>
            <div class="divided rounded-lg border bg-card px-2">
              <div v-for="f in inside.files" :key="f.name" class="flex min-h-13 items-center gap-3 px-2">
                <span class="[&>svg]:size-6"
                  ><Ghost v-if="f.ghost" class="text-muted-foreground" aria-label="Ghost" role="img" /><FileIcon
                    v-else
                    :name="f.name"
                    :class="!drive.here && 'text-muted-foreground! [stroke-dasharray:3_2.5]'" /></span
                ><span
                  class="min-w-0 flex-1 wrap-anywhere"
                  :class="(!!f.ghost || !drive.here) && 'text-muted-foreground'"
                  >{{ f.name
                  }}<span class="block text-xs text-muted-foreground"
                    >{{ f.ghost ? 'Only its name is here, the contents are in a cloud' : sizeText(f.size) }},
                    {{ dayOf(f.at) }}</span
                  ></span
                ><Badge v-if="f.ghost" variant="secondary">Ghost</Badge
                ><Badge v-else :variant="f.copies >= 3 ? 'success' : f.copies === 2 ? 'secondary' : 'warning'">{{
                  f.copies > 1 ? `${f.copies} drives` : 'Only here'
                }}</Badge
                ><RowMenu :label="`More for ${f.name}`" :choices="fileMenu(drive, at!.path, f.name)" />
              </div>
            </div>
          </section>
        </template>
      </template>

      <!-- all drives -->
      <template v-else>
        <section v-for="g in groups" :key="g.id" class="grid gap-2" :aria-labelledby="g.id">
          <div class="flex items-center gap-3">
            <Art :name="g.art" class="h-8 w-10 shrink-0" />
            <h2 :id="g.id" class="min-w-0 text-lg font-bold wrap-anywhere">{{ g.name }}</h2>
            <p v-if="g.host" class="flex items-center gap-1.5 text-sm text-muted-foreground">
              <i class="size-2.5 shrink-0 rounded-full" :class="g.on ? 'bg-success' : 'bg-muted-foreground'" />{{
                g.on ? 'On now' : `Last seen ${dayOf(g.seen)}`
              }}
            </p>
          </div>
          <div class="fluid-grid gap-4 [--min:19rem]">
            <DriveCard
              v-for="d in g.drives"
              :key="d.id"
              :drive="d"
              :on="g.on"
              @open="open(d.id)"
              @edit="editing = d.id"
            />
          </div>
        </section>

        <p class="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-muted-foreground">
          <span v-if="state.auto.filter(hostHere).length"
            >New drives are listed by themselves on {{ state.auto.filter(hostHere).join(', ') }}.</span
          ><Button v-if="lazy.length" size="sm" variant="secondary" @click="openDialog('drive')"
            >Do that on {{ lazy.join(', ') }} too</Button
          >
        </p>
        <Section
          title="Are your important files safe?"
          description="The 3-2-1 rule: 3 copies, on 2 kinds of storage, with 1 away from home."
        >
          <p v-if="!checks" class="px-2 text-muted-foreground" role="status">Comparing your drives</p>
          <p v-else-if="!checks.checks.length" class="px-2">
            Nothing is marked as important yet. Open a drive, and press the star on a folder you would hate to lose.
          </p>
          <div v-else class="divided">
            <div v-for="c in checks.checks" :key="c.drive + c.path" class="grid gap-2 px-2 py-3">
              <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
                <Star class="size-5 shrink-0 fill-current text-primary" /><button
                  type="button"
                  class="min-w-0 rounded-sm text-left underline-offset-4 outline-none wrap-anywhere hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
                  @click="open(c.drive, c.path)"
                >
                  {{ c.path || 'Everything' }}
                  <span class="text-muted-foreground">on {{ nameOf(c.drive) }}</span></button
                ><Badge
                  class="ml-auto"
                  :variant="c.files && c.good === c.files ? 'success' : c.good ? 'warning' : 'destructive'"
                  >{{
                    !c.files ? 'No files' : c.good === c.files ? 'Safe' : `${count(c.files - c.good)} at risk`
                  }}</Badge
                >
              </div>
              <ul v-if="c.files" class="flex flex-wrap gap-x-5 gap-y-1 text-sm">
                <li
                  v-for="[k, l, t] in RULES"
                  :key="k"
                  class="flex items-center gap-1.5"
                  :title="`${c[k]} of ${c.files} files are ${t}`"
                >
                  <component
                    :is="c[k] === c.files ? CheckIcon : X"
                    class="size-4"
                    :class="c[k] === c.files ? 'text-success' : 'text-destructive'"
                  />{{ l
                  }}<span v-if="c[k] !== c.files" class="text-muted-foreground"
                    >{{ c[k].toLocaleString('en') }} of {{ c.files.toLocaleString('en') }}</span
                  >
                </li>
              </ul>
              <p class="text-sm text-muted-foreground">
                Found on
                {{
                  Object.entries(c.on)
                    .sort((a, b) => b[1] - a[1])
                    .map(([i, n]) => `${nameOf(i)}${n < c.files ? ` (${n.toLocaleString('en')})` : ''}`)
                    .join(', ') || 'no drive'
                }}
              </p>
              <template v-if="c.missing.length"
                ><Button
                  size="sm"
                  variant="ghost"
                  class="w-fit px-2"
                  :aria-expanded="missing === c.drive + c.path"
                  @click="missing = missing === c.drive + c.path ? '' : c.drive + c.path"
                  >{{ missing === c.drive + c.path ? 'Hide the files' : 'Which files?' }}</Button
                >
                <ul v-if="missing === c.drive + c.path" class="grid gap-1 pl-2 text-sm">
                  <li v-for="f in c.missing" :key="f.path + f.name" class="wrap-anywhere">
                    {{ [f.path, f.name].filter(Boolean).join('/') }}
                    <span class="text-muted-foreground"
                      >on {{ f.copies }} {{ f.copies === 1 ? 'drive' : 'drives' }}</span
                    >
                  </li>
                  <li v-if="c.files - c.good > c.missing.length" class="text-muted-foreground">
                    and {{ (c.files - c.good - c.missing.length).toLocaleString('en') }} more
                  </li>
                </ul></template
              >
            </div>
          </div>
        </Section>

        <Section
          v-if="checks?.risk.length"
          title="On one drive only"
          description="Photos, videos and documents that would be gone with that drive. Say what matters, and it leaves this list."
        >
          <div class="divided">
            <div
              v-for="r in moreRisk ? checks.risk : checks.risk.slice(0, 8)"
              :key="r.drive + r.path"
              class="flex flex-wrap items-center gap-x-4 gap-y-2 px-2 py-2"
            >
              <div class="min-w-0 flex-1 basis-60">
                <button
                  type="button"
                  class="rounded-sm text-left underline-offset-4 outline-none wrap-anywhere hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
                  @click="open(r.drive, r.path)"
                >
                  {{ r.path || 'Not in a folder' }} <span class="text-muted-foreground">on {{ nameOf(r.drive) }}</span>
                </button>
                <p class="text-sm text-muted-foreground">
                  {{
                    [
                      r.photo && count(r.photo, 'photo', 'photos'),
                      r.video && count(r.video, 'video', 'videos'),
                      r.document && count(r.document, 'document', 'documents'),
                    ]
                      .filter(Boolean)
                      .join(', ')
                  }}, {{ sizeText(r.bytes) }}
                </p>
              </div>
              <div class="flex gap-2">
                <Button
                  size="sm"
                  variant="secondary"
                  :aria-label="`Important: ${r.path}`"
                  @click="mark(r.drive, r.path, 'keep')"
                  ><Star />Important</Button
                ><Button
                  size="sm"
                  variant="ghost"
                  :aria-label="`Does not matter: ${r.path}`"
                  @click="mark(r.drive, r.path, 'skip')"
                  >Does not matter</Button
                >
              </div>
            </div>
          </div>
          <Button
            v-if="checks.risk.length > 8"
            size="sm"
            variant="ghost"
            class="mt-2"
            :aria-expanded="moreRisk"
            @click="moreRisk = !moreRisk"
            >{{ moreRisk ? 'Show fewer' : `Show ${checks.risk.length - 8} more` }}</Button
          >
        </Section>
        <p class="flex items-start gap-2 text-sm text-muted-foreground">
          <ShieldCheck class="mt-0.5 size-4 shrink-0" />Files count as the same when their name and size match. Two
          folders on one disk count as one copy. A ghost, which is only a name with its contents in a cloud, does not
          count. This page only looks: your files stay where they are, and nothing in them is sent.
        </p>
        <p v-if="state.removed.length" class="flex flex-wrap items-center gap-2 text-sm text-muted-foreground">
          Removed:
          <Button
            v-for="d in state.removed"
            :key="d.id"
            size="sm"
            variant="ghost"
            :aria-label="`Bring back ${d.name}`"
            @click="bringBack(d.id)"
            ><RefreshCw />{{ d.name }}</Button
          >
        </p>
      </template>
    </template>

    <AddDriveDialog v-if="ui.dialog === 'drive'" :cloud="cloud" :auto="state?.auto || []" @nextcloud="readCloud()" />
    <DriveDialog
      v-if="editing && byId[editing]"
      :key="editing"
      :drive="byId[editing]"
      @close="editing = ''"
      @save="saveDrive"
      @remove="removeDrive"
    />
  </div>
</template>
