<script setup lang="ts">
// Your Nextcloud files, laid out with folders on top and files below.
import {
  ArrowDown,
  ArrowUp,
  Download,
  Eye,
  EyeOff,
  Folder,
  FolderInput,
  FolderPlus,
  FolderUp,
  LayoutGrid,
  List,
  Pencil,
  Plus,
  Search as SearchIcon,
  Settings2,
  Trash2,
  Upload,
  X,
} from '@lucide/vue'
import { computed, onMounted, onUnmounted, reactive, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CloudPlace from '@/components/CloudPlace.vue'
import AddCloudDialog from '@/components/dialogs/AddCloudDialog.vue'
import CloudDialog from '@/components/dialogs/CloudDialog.vue'
import MoveDialog from '@/components/dialogs/MoveDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FileIcon from '@/components/FileIcon.vue'
import Meter from '@/components/Meter.vue'
import PageHeader from '@/components/PageHeader.vue'
import type { Choice } from '@/components/RowMenu.vue'
import RowMenu from '@/components/RowMenu.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import type { Cloud, Entry, Place } from '@/lib/files'
import { byName, downloadUrl, join, list, sizeText, thumbUrl, upload } from '@/lib/files'
import { clock, dayOf } from '@/lib/model'
import { area } from '@/lib/route'
import { app, fail, say } from '@/lib/store'
import { confirm, openDialog, ui } from '@/lib/ui'

const cloud = ref<Cloud>()
const dir = ref('')
const entries = ref<Entry[]>()
const search = ref('')
const problem = ref('')
const crumbs = computed(() =>
  dir.value
    .split('/')
    .filter(Boolean)
    .map((name, i, a) => ({ name, path: '/' + a.slice(0, i + 1).join('/') })),
)
/* other places with files, next to Nextcloud */
const places = ref<Place[]>([])
const chosen = ref(0)
const adding = ref(false)
const place = computed(() => places.value.find(p => p.id === chosen.value))
onMounted(() => {
  if (app.mode === 'server')
    api({ op: 'clouds' }).then(l => {
      places.value = l
      returned()
    }, fail)
})
/* back from signing in at Google or Dropbox */
const returned = async () => {
  const how = new URLSearchParams(location.search).get('cloud')
  if (!how) return
  history.replaceState(null, '', location.pathname)
  if (+how) {
    chosen.value = +how
    say(`${place.value?.name || 'It'} is connected.`)
  } else if (how === 'error') fail((await api({ op: 'cloud_why' })).error || 'That did not work. Try again.')
  else
    fail(
      how === 'no'
        ? 'You did not give access, so nothing was connected.'
        : 'That took too long, or was used already. Start again from here.',
    )
}
const added = (r: { id: number; clouds: Place[] }) => {
  places.value = r.clouds
  chosen.value = r.id
  adding.value = false
}
const forget = async (p: Place) => {
  if (
    await confirm({
      title: `Disconnect ${p.name}?`,
      text: 'Quest base forgets its login. The files there stay.',
      yes: 'Disconnect',
      danger: true,
    })
  )
    api({ op: 'cloud_off', id: p.id }).then(l => {
      places.value = l
      chosen.value = 0
    }, fail)
}
/* how it looks, kept on this device */
const kept = (key: string, first: string) => {
  const v = ref(first)
  try {
    v.value = localStorage.getItem('quest-files-' + key) || first
  } catch {}
  return computed({
    get: () => v.value,
    set: x => {
      v.value = x
      try {
        localStorage.setItem('quest-files-' + key, x)
      } catch {}
    },
  })
}
const sort = kept('sort', 'name')
const way = kept('way', 'up')
const layout = kept('layout', 'grid')
const dots = kept('dots', '')
const hidden = computed(() => (entries.value || []).filter(e => e.name.startsWith('.')).length)
const shown = computed(() =>
  (entries.value || [])
    .filter(
      e => (dots.value || !e.name.startsWith('.')) && e.name.toLowerCase().includes(search.value.trim().toLowerCase()),
    )
    .sort(
      (a, b) =>
        (way.value === 'up' ? 1 : -1) *
        ((sort.value === 'new' ? a.at - b.at : sort.value === 'large' ? a.size - b.size : 0) || byName(a, b)),
    ),
)
/* names start at A, the others with the newest or largest */
const sortBy = (k: string) => {
  sort.value = k
  way.value = k === 'name' ? 'up' : 'down'
}
const folders = computed(() => shown.value.filter(e => e.folder))
const files = computed(() => shown.value.filter(e => !e.folder))
const choices = (e: Entry): Choice[] => [
  {
    name: e.folder ? 'Download as zip' : 'Download',
    icon: Download,
    href: downloadUrl(join(dir.value, e.name), e.folder),
  },
  { name: 'Rename', icon: Pencil, run: () => ask(e.name) },
  {
    name: 'Move',
    icon: FolderInput,
    run: () => {
      moving.value = e.name
    },
  },
  { name: 'Delete', icon: Trash2, danger: true, run: () => remove(e) },
]
const moving = ref('')
const move = (to: string) => {
  const n = moving.value
  moving.value = ''
  api({ op: 'nc_move', path: join(dir.value, n), to: join(to, n) }).then(() => {
    say(`Moved ${n}.`)
    open(dir.value)
  }, fail)
}
let asked = 0
const open = async (path: string) => {
  const mine = ++asked
  if (path !== dir.value) {
    entries.value = undefined
    search.value = ''
  }
  dir.value = path
  problem.value = ''
  try {
    const l = await list(path)
    if (mine === asked) entries.value = l
  } catch (x: any) {
    if (mine === asked) {
      entries.value = []
      problem.value = x.message
    }
  }
}
const got = (c: Cloud) => {
  const fresh = c.base && !cloud.value?.base
  cloud.value = c
  if (fresh) open('')
}
onMounted(() => {
  if (app.mode === 'server') api({ op: 'nc' }).then(got, fail)
})

/* uploads, one after the other */
interface Job {
  name: string
  size: number
  sent: number
  error: string
  stop: AbortController
}
const jobs = reactive<Job[]>([])
const over = ref(false)
const picker = ref<HTMLInputElement>()
const folderPicker = ref<HTMLInputElement>()
let chain = Promise.resolve()
const add = async (files: File[]) => {
  if (!files.length) return
  const to = dir.value
  const there = new Set(entries.value?.map(e => e.name))
  const twice = files.filter(f => there.has(f.name))
  if (
    twice.length &&
    !(await confirm({
      title: twice.length === 1 ? `Replace ${twice[0].name}?` : `Replace ${twice.length} files?`,
      text: 'Files with the same name are already here. Nextcloud keeps the old versions for a while.',
      yes: 'Replace',
      danger: true,
    }))
  )
    files = files.filter(f => !there.has(f.name))
  queue(
    files.map(f => ({ f, path: join(to, f.name), over: there.has(f.name) })),
    to,
  )
}
const queue = (list: { f: File; path: string; over: boolean }[], to: string) => {
  for (const { f, path, over: replace } of list) {
    const j = reactive<Job>({ name: f.name, size: f.size, sent: 0, error: '', stop: new AbortController() })
    jobs.push(j)
    chain = chain.then(async () => {
      try {
        if (!j.stop.signal.aborted) await upload(f, path, replace, j.stop.signal, n => (j.sent = n))
        drop(j)
        if (dir.value === to && !jobs.some(x => !x.error)) await open(to)
      } catch (x: any) {
        if (j.stop.signal.aborted) drop(j)
        else j.error = x.message
      }
    })
  }
}
/** A whole folder: makes the folders first, then sends what is in them. Nothing that is already there is replaced. */
const addFolder = async (files: File[]) => {
  const to = dir.value
  const list = files.filter(f => !f.webkitRelativePath.split('/').some(p => p === '.DS_Store' || p === 'Thumbs.db'))
  if (!list.length) return
  const dirs = [
    ...new Set(
      list.flatMap(f => {
        const p = f.webkitRelativePath.split('/').slice(0, -1)
        return p.map((_, i) => p.slice(0, i + 1).join('/'))
      }),
    ),
  ].sort()
  say(`Making ${dirs.length} ${dirs.length === 1 ? 'folder' : 'folders'} for ${list.length} files.`)
  for (const d of dirs) {
    try {
      await api({ op: 'nc_mkdir', path: join(to, d) })
    } catch (x: any) {
      if (!/already there/.test(x.message)) return fail(x)
    }
  }
  queue(
    list.map(f => ({ f, path: join(to, f.webkitRelativePath), over: false })),
    to,
  )
}
const drop = (j: Job) => {
  const i = jobs.indexOf(j)
  if (i >= 0) jobs.splice(i, 1)
}
const cancel = (j: Job) => {
  j.stop.abort()
  drop(j)
}
const pick = (e: Event, folder = false) => {
  const i = e.target as HTMLInputElement
  const l = [...(i.files || [])]
  i.value = ''
  folder ? addFolder(l) : add(l)
}
const dropped = (e: DragEvent) => {
  over.value = false
  if (cloud.value?.base && !place.value) add([...(e.dataTransfer?.files || [])])
}
const leave = (e: BeforeUnloadEvent) => {
  if (jobs.some(j => !j.error)) e.preventDefault()
}
onMounted(() => addEventListener('beforeunload', leave))
onUnmounted(() => removeEventListener('beforeunload', leave))

/* work can live in one folder of the personal Nextcloud */
const sharing = ref(false)
const openSharing = () => {
  sharing.value = true
  name.value = 'Work'
  wrong.value = ''
}
const share = async () => {
  if (!name.value.trim()) return void (wrong.value = 'Give the folder a name.')
  try {
    const c = await api({ op: 'nc_same', path: name.value.trim() })
    sharing.value = false
    got(c)
  } catch (x: any) {
    wrong.value = x.message
  }
}

/* one box for a name: a new folder, or a rename */
const naming = ref<{ old: string } | null>(null)
const name = ref('')
const wrong = ref('')
const ask = (old = '') => {
  naming.value = { old }
  name.value = old
  wrong.value = ''
}
const saveName = async () => {
  const n = name.value.trim()
  const old = naming.value!.old
  if (!n || /[\\/]/.test(n)) return void (wrong.value = n ? 'A name cannot contain a slash.' : 'Give it a name first.')
  if (n === old) return void (naming.value = null)
  try {
    await api(
      old
        ? { op: 'nc_move', path: join(dir.value, old), to: join(dir.value, n) }
        : { op: 'nc_mkdir', path: join(dir.value, n) },
    )
    naming.value = null
    open(dir.value)
  } catch (x: any) {
    wrong.value = x.message
  }
}
const remove = async (e: Entry) => {
  if (
    await confirm({
      title: `Delete ${e.name}?`,
      text: `${e.folder ? 'Everything in this folder goes' : 'It goes'} to Deleted files in Nextcloud, where you can bring it back for a while.`,
      yes: 'Delete',
      danger: true,
    })
  )
    api({ op: 'nc_delete', path: join(dir.value, e.name) }).then(() => {
      say(`${e.name} is in Nextcloud's Deleted files.`)
      open(dir.value)
    }, fail)
}
</script>

<template>
  <div
    class="grid gap-5"
    @dragover.prevent="over = !!cloud?.base && !place"
    @dragleave.self="over = false"
    @drop.prevent="dropped"
  >
    <PageHeader
      title="Files"
      :description="
        place
          ? place.url.replace(/^https?:\/\//, '')
          : cloud?.base
            ? `${cloud.root ? `The folder ${cloud.root} in your` : 'Your'} Nextcloud at ${cloud.base.replace(/^https?:\/\//, '')}`
            : ''
      "
    >
      <template v-if="cloud?.base && !place">
        <Button @click="picker?.click()"><Upload />Upload files</Button>
        <Button variant="secondary" class="max-md:hidden" @click="folderPicker?.click()"
          ><FolderUp />Upload folder</Button
        >
        <Button variant="secondary" @click="ask()"><FolderPlus />New folder</Button>
        <Button
          variant="ghost"
          size="icon"
          class="max-sm:flex-none!"
          aria-label="Nextcloud settings"
          title="Nextcloud settings"
          @click="openDialog('cloud')"
          ><Settings2
        /></Button>
      </template>
    </PageHeader>
    <div v-if="app.mode === 'server' && cloud" class="flex flex-wrap items-center gap-2">
      <ToggleGroup
        v-if="places.length"
        type="single"
        variant="outline"
        aria-label="Where the files are"
        :spacing="1"
        :model-value="String(place ? chosen : 0)"
        class="flex-wrap"
        @update:model-value="$event && (chosen = Number($event))"
      >
        <ToggleGroupItem
          v-for="p in [{ id: 0, name: 'Nextcloud' }, ...places]"
          :key="p.id"
          :value="String(p.id)"
          class="h-10 bg-card px-3.5 data-[state=on]:border-primary data-[state=on]:bg-primary data-[state=on]:text-primary-foreground pointer-coarse:h-11"
          >{{ p.name }}</ToggleGroupItem
        >
      </ToggleGroup>
      <Button variant="ghost" @click="adding = true"><Plus />{{ 'Add a place' }}</Button>
    </div>
    <input ref="picker" type="file" multiple class="hidden" aria-label="Files to upload" @change="pick($event)" />
    <input
      ref="folderPicker"
      type="file"
      webkitdirectory
      class="hidden"
      aria-label="Folder to upload"
      @change="pick($event, true)"
    />
    <EmptyState
      v-if="app.mode !== 'server'"
      art="server"
      title="This page needs your own server"
      text="It connects your server to your Nextcloud."
    />
    <CloudPlace v-else-if="place" :key="place.id" :place="place" @remove="forget(place)" />
    <EmptyState
      v-else-if="cloud && !cloud.base"
      art="storage"
      :title="area === 'work' ? 'Files for work' : 'Your Nextcloud files, here'"
      :text="
        area === 'work'
          ? 'Work has files of its own. Connect another Nextcloud, or use one folder of your personal one. Nothing else in it shows here.'
          : 'Look, download and upload without leaving this page, and back up Quest base there every day.'
      "
    >
      <div class="flex flex-wrap justify-center gap-2">
        <Button @click="openDialog('cloud')">Connect Nextcloud</Button
        ><Button v-if="cloud.other" variant="secondary" @click="openSharing">Use a folder of my personal one</Button>
      </div>
    </EmptyState>
    <template v-else-if="cloud">
      <div class="flex flex-wrap items-center gap-3">
        <div class="relative min-w-0 flex-1 basis-full sm:basis-64">
          <SearchIcon
            class="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground"
          /><Input
            v-model="search"
            type="search"
            placeholder="Search in this folder"
            aria-label="Search in this folder"
            class="pl-9"
          />
        </div>
        <Button
          variant="secondary"
          size="icon"
          :aria-label="layout === 'grid' ? 'Show files as a list' : 'Show files as pictures'"
          :title="layout === 'grid' ? 'List' : 'Pictures'"
          @click="layout = layout === 'grid' ? 'list' : 'grid'"
          ><component :is="layout === 'grid' ? List : LayoutGrid"
        /></Button>
        <Button v-if="hidden" variant="secondary" title="Files that start with a dot" @click="dots = dots ? '' : 'show'"
          ><component :is="dots ? EyeOff : Eye" />{{ dots ? 'Hide' : 'Show' }} {{ hidden }} hidden</Button
        >
      </div>
      <div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <nav aria-label="Folder" class="-mx-2 flex min-w-0 flex-1 basis-60 flex-wrap items-center text-lg">
          <Button variant="ghost" class="px-2 text-lg" :aria-current="!dir ? 'page' : undefined" @click="open('')"
            >My files</Button
          >
          <template v-for="c in crumbs" :key="c.path"
            ><span aria-hidden="true" class="text-muted-foreground">/</span
            ><Button
              variant="ghost"
              class="h-auto min-h-9 max-w-full shrink px-2 text-lg whitespace-normal wrap-anywhere"
              :aria-current="c.path === dir ? 'page' : undefined"
              @click="open(c.path)"
              >{{ c.name }}</Button
            ></template
          >
        </nav>
        <div class="flex items-center gap-1">
          <div class="w-32">
            <NativeSelect :model-value="sort" aria-label="Sort by" @update:model-value="sortBy(String($event))"
              ><option value="name">Name</option>
              <option value="new">Changed</option>
              <option value="large">Size</option></NativeSelect
            >
          </div>
          <Button
            variant="secondary"
            size="icon"
            class="rounded-full"
            :aria-label="way === 'up' ? 'Sorted upwards. Turn it around' : 'Sorted downwards. Turn it around'"
            title="Turn the order around"
            @click="way = way === 'up' ? 'down' : 'up'"
            ><component :is="way === 'up' ? ArrowUp : ArrowDown"
          /></Button>
        </div>
      </div>

      <Section v-if="jobs.length" title="Uploading" :description="jobs.length > 6 ? `${jobs.length} to go` : ''">
        <div class="divided">
          <Item v-for="j in jobs.slice(0, 6)" :key="j.name + j.size" size="sm" class="px-2">
            <ItemContent class="min-w-0"
              ><ItemTitle class="text-base wrap-anywhere">{{ j.name }}</ItemTitle
              ><ItemDescription :class="j.error && 'text-destructive'">{{
                j.error || `${sizeText(j.sent)} of ${sizeText(j.size)}`
              }}</ItemDescription
              ><Meter
                v-if="!j.error"
                class="mt-1"
                :value="j.size ? (j.sent / j.size) * 100 : 0"
                :label="`Sent of ${j.name}`"
            /></ItemContent>
            <ItemActions
              ><Button
                size="icon"
                variant="ghost"
                :aria-label="`${j.error ? 'Hide' : 'Stop'} ${j.name}`"
                @click="cancel(j)"
                ><X /></Button
            ></ItemActions>
          </Item>
        </div>
      </Section>

      <p
        v-if="over"
        class="rounded-xl border-2 border-dashed border-primary px-4 py-6 text-center text-lg"
        role="status"
      >
        Let go to upload into {{ crumbs.at(-1)?.name || 'My files' }}
      </p>
      <p v-if="problem" class="text-destructive" role="alert">{{ problem }}</p>
      <p v-else-if="!entries" class="text-muted-foreground" role="status">Opening the folder</p>
      <EmptyState
        v-else-if="!shown.length"
        art="storage"
        :title="search ? 'Nothing matches' : hidden ? 'Only hidden files here' : 'This folder is empty'"
        :text="
          search
            ? 'Try another search.'
            : hidden
              ? 'Press the eye to see them.'
              : 'Drop files here, or press Upload files.'
        "
      />
      <template v-else>
        <section v-if="folders.length" aria-label="Folders">
          <h2 class="sr-only">Folders</h2>
          <div class="file-grid">
            <div
              v-for="e in folders"
              :key="e.name"
              class="relative flex h-13 items-center gap-3 rounded-xl bg-card pl-4 hover:bg-accent max-sm:gap-2 max-sm:pl-3 sm:pr-1"
            >
              <Folder class="size-5 shrink-0 fill-current text-shelf" />
              <button
                type="button"
                class="min-w-0 flex-1 truncate text-left outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                :title="e.name"
                @click="open(join(dir, e.name))"
              >
                {{ e.name }}
              </button>
              <RowMenu :label="`More for ${e.name}`" :choices="choices(e)" />
            </div>
          </div>
        </section>
        <section v-if="files.length" aria-label="Files">
          <h2 class="sr-only">Files</h2>
          <div v-if="layout === 'grid'" class="file-grid">
            <div
              v-for="e in files"
              :key="e.name"
              class="relative grid min-w-0 content-start rounded-xl bg-card p-2 pt-1 hover:bg-accent"
            >
              <div class="flex min-w-0 items-center gap-3 pl-2 max-sm:-mr-2 max-sm:gap-2 max-sm:pl-1">
                <span class="shrink-0 [&>svg]:size-5"><FileIcon :name="e.name" /></span>
                <a
                  :href="downloadUrl(join(dir, e.name))"
                  download
                  class="min-w-0 flex-1 truncate outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                  :title="`Download ${e.name}`"
                  :aria-description="`${sizeText(e.size)}, ${dayOf(e.at)}`"
                  >{{ e.name }}</a
                >
                <RowMenu :label="`More for ${e.name}`" :choices="choices(e)" />
              </div>
              <span class="grid aspect-5/4 place-items-center overflow-hidden rounded-lg bg-background [&>svg]:size-16"
                ><FileIcon :name="e.name" :thumb="e.thumb ? thumbUrl(join(dir, e.name), e.at) : ''"
              /></span>
            </div>
          </div>
          <div v-else class="divided rounded-lg border bg-card px-2">
            <div
              v-for="e in files"
              :key="e.name"
              class="relative flex min-h-13 items-center gap-3 rounded-md px-2 hover:bg-accent/40"
            >
              <span class="grid size-8 shrink-0 place-items-center overflow-hidden [&>svg]:size-6"
                ><FileIcon :name="e.name" :thumb="e.thumb ? thumbUrl(join(dir, e.name), e.at) : ''"
              /></span>
              <a
                :href="downloadUrl(join(dir, e.name))"
                download
                class="min-w-0 flex-1 outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                :title="`Download ${e.name}`"
                >{{ e.name
                }}<span class="block text-xs text-muted-foreground sm:hidden"
                  >{{ sizeText(e.size) }}, {{ dayOf(e.at) }}</span
                ></a
              >
              <span class="w-36 shrink-0 text-sm text-muted-foreground max-sm:hidden">{{ clock(e.at) }}</span><span
                class="w-20 shrink-0 text-right text-sm text-muted-foreground max-sm:hidden"
                >{{ sizeText(e.size) }}</span
              >
              <RowMenu :label="`More for ${e.name}`" :choices="choices(e)" />
            </div>
          </div>
        </section>
      </template>
      <p class="flex flex-wrap gap-x-5 gap-y-1 text-sm">
        <span class="text-muted-foreground">Press a file to download it. You can also drop files onto this page.</span
        ><a
          :href="cloud.base + '/index.php/apps/files'"
          target="_blank"
          rel="noopener"
          class="underline underline-offset-4"
          >Open Nextcloud</a
        >
      </p>
    </template>

    <AddCloudDialog v-if="adding" @close="adding = false" @added="added" />
    <MoveDialog v-if="moving" :name="moving" :from="dir" @close="moving = ''" @move="move" />
    <CloudDialog v-if="ui.dialog === 'cloud' && cloud" :model-value="cloud" @update:model-value="got" />
    <AppDialog
      v-if="sharing"
      open
      title="Which folder is for work?"
      description="A folder in your personal Nextcloud. It is made when it is not there yet."
      @close="sharing = false"
    >
      <form id="sharing" novalidate @submit.prevent="share">
        <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
          ><FieldLabel for="share-name">Folder</FieldLabel
          ><Input id="share-name" v-model="name" autocomplete="off" :aria-invalid="!!wrong || undefined" /><FieldError
            v-if="wrong"
            >{{ wrong }}</FieldError
          ></Field
        >
      </form>
      <template #footer
        ><Button type="submit" form="sharing">Use this folder</Button
        ><Button type="button" variant="secondary" @click="sharing = false">Cancel</Button></template
      >
    </AppDialog>
    <AppDialog v-if="naming" open :title="naming.old ? `Rename ${naming.old}` : 'New folder'" @close="naming = null">
      <form id="naming" novalidate @submit.prevent="saveName">
        <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
          ><FieldLabel for="file-name">Name</FieldLabel
          ><Input id="file-name" v-model="name" autocomplete="off" :aria-invalid="!!wrong || undefined" /><FieldError
            v-if="wrong"
            >{{ wrong }}</FieldError
          ></Field
        >
      </form>
      <template #footer
        ><Button type="submit" form="naming">Save</Button
        ><Button type="button" variant="secondary" @click="naming = null">Cancel</Button></template
      >
    </AppDialog>
  </div>
</template>
