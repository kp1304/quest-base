<script setup lang="ts">
// What a search found: folders first, then files.
import { Folder as FolderIcon, Ghost } from '@lucide/vue'
import EmptyState from '@/components/EmptyState.vue'
import FileIcon from '@/components/FileIcon.vue'
import PlaceLine from '@/components/PlaceLine.vue'
import RowMenu from '@/components/RowMenu.vue'
import { count, placeOf } from '@/lib/drives'
import { sizeText } from '@/lib/files'
import { dayOf } from '@/lib/model'
import { useDrivesPage } from './drivesPage'

const { byId, found, open, folderMenu, fileMenu } = useDrivesPage()
</script>

<template>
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
            <div class="text-sm text-muted-foreground"><PlaceLine :drive="byId[f.drive!]" />{{ count(f.files) }}</div>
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
        <div v-for="f in found.files" :key="f.drive! + f.path + '/' + f.name" class="flex items-center gap-3 px-2 py-2">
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
</template>
