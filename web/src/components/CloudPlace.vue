<script setup lang="ts">
// The files on a Synology or another place. You can look and download here, never change anything.
import { Download, Folder, Search as SearchIcon, Unplug } from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FileIcon from '@/components/FileIcon.vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import type { Entry, Place } from '@/lib/files'
import { byName, downloadUrl, join, sizeText } from '@/lib/files'
import { clock, dayOf } from '@/lib/model'

const props = defineProps<{ place: Place }>()
defineEmits<{ remove: [] }>()
const dir = ref('')
const entries = ref<Entry[]>()
const problem = ref('')
const search = ref('')
// Google Drive knows a folder by its id, so the way there is kept with the names.
const crumbs = ref<{ name: string; path: string }[]>([])
const pathOf = (e: Entry) => e.path || join(dir.value, e.name)
let asked = 0
const open = async (path: string, name = '') => {
  const mine = ++asked
  const at = crumbs.value.findIndex(c => c.path === path)
  crumbs.value = !path ? [] : at >= 0 ? crumbs.value.slice(0, at + 1) : [...crumbs.value, { name, path }]
  dir.value = path
  entries.value = undefined
  problem.value = ''
  search.value = ''
  try {
    const l = await api({ op: 'cloud_list', id: props.place.id, path })
    if (mine === asked) entries.value = l
  } catch (x: any) {
    if (mine === asked) {
      entries.value = []
      problem.value = x.message
    }
  }
}
onMounted(() => open(''))
const shown = computed(() =>
  (entries.value || [])
    .filter(e => !e.name.startsWith('.') && e.name.toLowerCase().includes(search.value.trim().toLowerCase()))
    .sort((a, b) => +b.folder - +a.folder || byName(a, b)),
)
</script>

<template>
  <div class="grid gap-5">
    <div class="flex flex-wrap items-center gap-3">
      <div class="relative min-w-0 flex-1 basis-60">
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
      <Button variant="ghost" @click="$emit('remove')"><Unplug />Disconnect</Button>
    </div>
    <nav aria-label="Folder" class="-mx-2 flex min-w-0 flex-wrap items-center text-lg">
      <Button variant="ghost" class="px-2 text-lg" :aria-current="!dir ? 'page' : undefined" @click="open('')">{{
        place.name
      }}</Button>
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
    <p v-if="problem" class="text-destructive" role="alert">
      {{ problem }} <button type="button" class="underline" @click="open(dir)">Try again</button>
    </p>
    <p v-else-if="!entries" class="text-muted-foreground" role="status">Opening the folder</p>
    <EmptyState
      v-else-if="!shown.length"
      art="storage"
      :title="search ? 'Nothing matches' : 'Nothing to see here'"
      :text="
        search
          ? 'Try another search.'
          : dir || place.kind !== 'dav'
            ? ''
            : 'Give the user you signed in with permission to read a shared folder.'
      "
    />
    <div v-else class="divided rounded-lg border bg-card px-2">
      <div
        v-for="e in shown"
        :key="pathOf(e)"
        class="relative flex min-h-13 items-center gap-3 rounded-md border border-transparent px-2 hover:bg-accent/40"
      >
        <span class="grid size-8 shrink-0 place-items-center [&>svg]:size-6"
          ><Folder v-if="e.folder" class="fill-current text-shelf" /><FileIcon v-else :name="e.name"
        /></span>
        <button
          v-if="e.folder"
          type="button"
          class="min-w-0 flex-1 py-2 text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
          @click="open(pathOf(e), e.name)"
        >
          {{ e.name }}
        </button>
        <template v-else>
          <a
            :href="downloadUrl(pathOf(e), false, place.id)"
            download
            class="min-w-0 flex-1 py-2 outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
            :title="`Download ${e.name}`"
            >{{ e.name
            }}<span class="block text-xs text-muted-foreground sm:hidden"
              >{{ e.size ? sizeText(e.size) + ', ' : '' }}{{ dayOf(e.at) }}</span
            ></a
          >
          <span class="w-36 shrink-0 text-sm text-muted-foreground max-sm:hidden">{{ clock(e.at) }}</span><span
            class="w-20 shrink-0 text-right text-sm text-muted-foreground max-sm:hidden"
            >{{ e.size ? sizeText(e.size) : '' }}</span
          >
          <Download class="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
        </template>
      </div>
    </div>
    <p class="text-sm text-muted-foreground">
      You can look and download here. Nothing on {{ place.name }} can be changed from this page.<template
        v-if="place.kind !== 'dav'"
      >
        <a :href="place.url" target="_blank" rel="noopener noreferrer" class="underline underline-offset-4"
          >Open {{ place.kind === 'google' ? 'Google Drive' : 'Dropbox' }}</a
        ></template
      ><template v-if="place.url.startsWith('http:')">
        This connection is not encrypted, so it is only fit for your own network.</template
      >
    </p>
  </div>
</template>
