<script setup lang="ts">
// One folder of one drive: where it is, if it is important, and what is in it.
import { Ban, Folder as FolderIcon, Ghost, HeartPulse, Pencil, RefreshCw, Star } from '@lucide/vue'
import EmptyState from '@/components/EmptyState.vue'
import FileIcon from '@/components/FileIcon.vue'
import PlaceLine from '@/components/PlaceLine.vue'
import RowMenu from '@/components/RowMenu.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { count, HEALTH, HEALTH_LOOK, healthText, placeOf } from '@/lib/drives'
import { sizeText } from '@/lib/files'
import { dayOf } from '@/lib/model'
import { useDrivesPage } from './drivesPage'

const { at, drive, inside, problem, open, mark, own, level, folderMenu, fileMenu, editing, reading, readCloud } =
  useDrivesPage()
const last = (p: string) => p.slice(p.lastIndexOf('/') + 1)
</script>

<template>
  <template v-if="drive">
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
        ><Button v-if="!at!.path" size="sm" variant="secondary" @click="editing = drive.id"><Pencil />Edit drive</Button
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
            ><span class="min-w-0 flex-1 wrap-anywhere" :class="(!!f.ghost || !drive.here) && 'text-muted-foreground'"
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
</template>
