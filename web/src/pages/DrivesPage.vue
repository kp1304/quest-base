<script setup lang="ts">
// What is on every disk, also when it is in a drawer, and which important files have too few copies.
import { Plus, RefreshCw, Search as SearchIcon } from '@lucide/vue'
import { computed } from 'vue'
import AddDriveDialog from '@/components/dialogs/AddDriveDialog.vue'
import DriveDialog from '@/components/dialogs/DriveDialog.vue'
import DriveFolder from '@/components/drives/DriveFolder.vue'
import DriveOverview from '@/components/drives/DriveOverview.vue'
import DriveResults from '@/components/drives/DriveResults.vue'
import { startDrivesPage } from '@/components/drives/drivesPage'
import EmptyState from '@/components/EmptyState.vue'
import PageHeader from '@/components/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { fullName } from '@/lib/drives'
import { app } from '@/lib/store'
import { openDialog, ui } from '@/lib/ui'

const {
  state,
  cloud,
  byId,
  reading,
  readCloud,
  at,
  drive,
  open,
  toOverview,
  text,
  type,
  found,
  editing,
  saveDrive,
  removeDrive,
} = startDrivesPage()
const crumbs = computed(() =>
  (at.value?.path || '')
    .split('/')
    .filter(Boolean)
    .map((name, i, a) => ({ name, path: a.slice(0, i + 1).join('/') })),
)
const TYPE_NAMES = [
  ['', 'Every kind'],
  ['photo', 'Photos'],
  ['video', 'Videos'],
  ['document', 'Documents'],
  ['music', 'Music'],
  ['archive', 'Archives'],
]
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

      <DriveResults v-if="found" />
      <DriveFolder v-else-if="drive" />
      <DriveOverview v-else />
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
