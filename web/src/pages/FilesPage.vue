<script setup lang="ts">
// Your Nextcloud files, laid out with folders on top and files below.
import {
  ArrowDown,
  ArrowUp,
  Download,
  Eye,
  EyeOff,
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
} from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import CloudPlace from '@/components/CloudPlace.vue'
import AddCloudDialog from '@/components/dialogs/AddCloudDialog.vue'
import CloudDialog from '@/components/dialogs/CloudDialog.vue'
import MoveDialog from '@/components/dialogs/MoveDialog.vue'
import NameDialog from '@/components/dialogs/NameDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FileList from '@/components/files/FileList.vue'
import UploadList from '@/components/files/UploadList.vue'
import { useUploads } from '@/components/files/uploads'
import PageHeader from '@/components/PageHeader.vue'
import type { Choice } from '@/components/RowMenu.vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import type { Cloud, Entry, Place } from '@/lib/files'
import { byName, downloadUrl, join, list } from '@/lib/files'
import { keep, kept } from '@/lib/keep'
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
const choice = (key: string, first: string) => {
  const v = ref(kept('quest-files-' + key) || first)
  return computed({
    get: () => v.value,
    set: x => {
      v.value = x
      keep('quest-files-' + key, x)
    },
  })
}
const sort = choice('sort', 'name')
const way = choice('way', 'up')
const layout = choice('layout', 'grid')
const dots = choice('dots', '')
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

/* uploads */
const over = ref(false)
const picker = ref<HTMLInputElement>()
const folderPicker = ref<HTMLInputElement>()
const { jobs, add, addFolder, cancel } = useUploads(dir, entries, path => open(path))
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

/* work can live in one folder of the personal Nextcloud */
const sharing = ref(false)
const share = async (name: string) => {
  if (!name) throw new Error('Give the folder a name.')
  got(await api({ op: 'nc_same', path: name }))
}

/* a new folder, or a new name for something */
const naming = ref<{ old: string } | null>(null)
const ask = (old = '') => {
  naming.value = { old }
}
const saveName = async (name: string) => {
  const { old } = naming.value!
  if (!name) throw new Error('Give it a name first.')
  if (/[\\/]/.test(name)) throw new Error('A name cannot contain a slash.')
  if (name === old) return
  await api(
    old
      ? { op: 'nc_move', path: join(dir.value, old), to: join(dir.value, name) }
      : { op: 'nc_mkdir', path: join(dir.value, name) },
  )
  open(dir.value)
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
        ><Button v-if="cloud.other" variant="secondary" @click="sharing = true">Use a folder of my personal one</Button>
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

      <UploadList v-if="jobs.length" :jobs="jobs" @cancel="cancel" />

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
      <FileList v-else :dir="dir" :entries="shown" :layout="layout" :choices="choices" @open="open" />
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
    <NameDialog
      v-if="sharing"
      title="Which folder is for work?"
      description="A folder in your personal Nextcloud. It is made when it is not there yet."
      label="Folder"
      button="Use this folder"
      start="Work"
      :save="share"
      @close="sharing = false"
    />
    <NameDialog
      v-if="naming"
      :title="naming.old ? `Rename ${naming.old}` : 'New folder'"
      label="Name"
      button="Save"
      :start="naming.old"
      :save="saveName"
      @close="naming = null"
    />
  </div>
</template>
