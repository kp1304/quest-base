<script setup lang="ts">
// The folders and files in one folder of your Nextcloud, as pictures or as a list.
import { Folder } from '@lucide/vue'
import { computed } from 'vue'
import FileIcon from '@/components/FileIcon.vue'
import type { Choice } from '@/components/RowMenu.vue'
import RowMenu from '@/components/RowMenu.vue'
import type { Entry } from '@/lib/files'
import { downloadUrl, join, sizeText, thumbUrl } from '@/lib/files'
import { clock, dayOf } from '@/lib/model'

/** `choices` gives the menu of each one. */
const props = defineProps<{ dir: string; entries: Entry[]; layout: string; choices: (e: Entry) => Choice[] }>()
const emit = defineEmits<{ open: [path: string] }>()
const folders = computed(() => props.entries.filter(e => e.folder))
const files = computed(() => props.entries.filter(e => !e.folder))
</script>

<template>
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
          @click="emit('open', join(dir, e.name))"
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
