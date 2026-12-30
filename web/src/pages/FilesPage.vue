<script setup lang="ts">
// Your Nextcloud files: look, download, upload, rename and delete.
import { Download, File as FileIcon, Folder, FolderPlus, Pencil, Search as SearchIcon, Settings2, Trash2, Upload, X } from '@lucide/vue'
import { computed, onMounted, onUnmounted, reactive, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CloudDialog from '@/components/dialogs/CloudDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import Meter from '@/components/Meter.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemMedia, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Cloud, Entry } from '@/lib/files'
import { downloadUrl, join, list, sizeText, upload } from '@/lib/files'
import { clock } from '@/lib/model'
import { app, fail, say } from '@/lib/store'
import { confirm, openDialog, ui } from '@/lib/ui'

const cloud = ref<Cloud>(), dir = ref(''), entries = ref<Entry[]>(), search = ref(''), problem = ref('')
const crumbs = computed(() => dir.value.split('/').filter(Boolean).map((name, i, a) => ({ name, path: '/' + a.slice(0, i + 1).join('/') })))
const shown = computed(() => (entries.value || []).filter(e => e.name.toLowerCase().includes(search.value.trim().toLowerCase())))
let asked = 0
const open = async (path: string) => {
  const mine = ++asked
  if (path !== dir.value) { entries.value = undefined; search.value = '' }
  dir.value = path; problem.value = ''
  try { const l = await list(path); if (mine === asked) entries.value = l }
  catch (x: any) { if (mine === asked) { entries.value = []; problem.value = x.message } }
}
const got = (c: Cloud) => { const fresh = c.base && !cloud.value?.base; cloud.value = c; if (fresh) open('') }
onMounted(() => { if (app.mode === 'server') api({ op: 'nc' }).then(got, fail) })

/* uploads, one after the other */
interface Job { name: string, size: number, sent: number, error: string, stop: AbortController }
const jobs = reactive<Job[]>([]), over = ref(false), picker = ref<HTMLInputElement>()
let chain = Promise.resolve()
const add = async (files: File[]) => {
  const to = dir.value, there = new Set(entries.value?.map(e => e.name)), twice = files.filter(f => there.has(f.name))
  if (twice.length && !await confirm({ title: twice.length === 1 ? `Replace ${twice[0].name}?` : `Replace ${twice.length} files?`, text: 'Files with the same name are already here. Nextcloud keeps the old versions for a while.', yes: 'Replace', danger: true })) files = files.filter(f => !there.has(f.name))
  for (const f of files) {
    const j = reactive<Job>({ name: f.name, size: f.size, sent: 0, error: '', stop: new AbortController() })
    jobs.push(j)
    chain = chain.then(async () => {
      try { if (!j.stop.signal.aborted) await upload(f, join(to, f.name), there.has(f.name), j.stop.signal, n => j.sent = n); drop(j); if (dir.value === to) await open(to) }
      catch (x: any) { if (j.stop.signal.aborted) drop(j); else j.error = x.message }
    })
  }
}
const drop = (j: Job) => { const i = jobs.indexOf(j); if (i >= 0) jobs.splice(i, 1) }
const cancel = (j: Job) => { j.stop.abort(); drop(j) }
const pick = (e: Event) => { const i = e.target as HTMLInputElement; add([...i.files || []]); i.value = '' }
const leave = (e: BeforeUnloadEvent) => { if (jobs.some(j => !j.error)) e.preventDefault() }
onMounted(() => addEventListener('beforeunload', leave))
onUnmounted(() => removeEventListener('beforeunload', leave))

/* one box for a name: a new folder, or a rename */
const naming = ref<{ old: string } | null>(null), name = ref(''), wrong = ref('')
const ask = (old = '') => { naming.value = { old }; name.value = old; wrong.value = '' }
const saveName = async () => {
  const n = name.value.trim(), old = naming.value!.old
  if (!n || /[\\/]/.test(n)) return void (wrong.value = n ? 'A name cannot contain a slash.' : 'Give it a name first.')
  if (n === old) return void (naming.value = null)
  try { await api(old ? { op: 'nc_move', path: join(dir.value, old), to: join(dir.value, n) } : { op: 'nc_mkdir', path: join(dir.value, n) }); naming.value = null; open(dir.value) }
  catch (x: any) { wrong.value = x.message }
}
const remove = async (e: Entry) => {
  if (await confirm({ title: `Delete ${e.name}?`, text: `${e.folder ? 'Everything in this folder goes' : 'It goes'} to Deleted files in Nextcloud, where you can bring it back for a while.`, yes: 'Delete', danger: true }))
    api({ op: 'nc_delete', path: join(dir.value, e.name) }).then(() => { say(`${e.name} is in Nextcloud's Deleted files.`); open(dir.value) }, fail)
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Files">
      <template v-if="cloud?.base">
        <Button variant="secondary" @click="openDialog('cloud')"><Settings2 />Nextcloud</Button>
        <Button variant="secondary" @click="ask()"><FolderPlus />New folder</Button>
        <Button @click="picker?.click()"><Upload />Upload</Button>
      </template>
    </PageHeader>
    <input ref="picker" type="file" multiple class="hidden" aria-label="Files to upload" @change="pick">
    <EmptyState v-if="app.mode !== 'server'" art="server" title="This page needs your own server" text="It connects your server to your Nextcloud." />
    <EmptyState v-else-if="cloud && !cloud.base" art="storage" title="Your Nextcloud files, here" text="Look, download and upload without leaving this page, and back up Quest base there every day.">
      <Button @click="openDialog('cloud')">Connect Nextcloud</Button>
    </EmptyState>
    <template v-else-if="cloud">
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <nav aria-label="Folder" class="flex min-w-0 flex-wrap items-center gap-1">
          <Button variant="ghost" size="sm" :aria-current="!dir ? 'page' : undefined" @click="open('')">All files</Button>
          <template v-for="c in crumbs" :key="c.path"><span aria-hidden="true" class="text-muted-foreground">/</span><Button variant="ghost" size="sm" class="h-auto min-h-9 max-w-full shrink whitespace-normal wrap-anywhere" :aria-current="c.path === dir ? 'page' : undefined" @click="open(c.path)">{{ c.name }}</Button></template>
        </nav>
        <div class="relative w-full sm:ml-auto sm:w-64"><SearchIcon class="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" /><Input v-model="search" type="search" placeholder="Search in this folder" aria-label="Search in this folder" class="pl-9" /></div>
      </div>

      <Section v-if="jobs.length" title="Uploading">
        <div class="divided">
          <Item v-for="j in jobs" :key="j.name + j.size" size="sm" class="px-2">
            <ItemContent class="min-w-0"><ItemTitle class="text-base wrap-anywhere">{{ j.name }}</ItemTitle><ItemDescription :class="j.error && 'text-destructive'">{{ j.error || `${sizeText(j.sent)} of ${sizeText(j.size)}` }}</ItemDescription><Meter v-if="!j.error" class="mt-1" :value="j.size ? j.sent / j.size * 100 : 0" :label="`Sent of ${j.name}`" /></ItemContent>
            <ItemActions><Button size="icon" variant="ghost" :aria-label="`${j.error ? 'Hide' : 'Stop'} ${j.name}`" @click="cancel(j)"><X /></Button></ItemActions>
          </Item>
        </div>
      </Section>

      <div class="rounded-xl border-2 border-dashed p-1 transition-colors" :class="over ? 'border-primary' : 'border-transparent'" @dragover.prevent="over = true" @dragleave="over = false" @drop.prevent="over = false; add([...$event.dataTransfer?.files || []])">
        <p v-if="problem" class="px-2 py-3 text-destructive" role="alert">{{ problem }}</p>
        <p v-else-if="!entries" class="px-2 py-3 text-muted-foreground" role="status">Opening the folder</p>
        <EmptyState v-else-if="!shown.length" art="storage" :title="entries.length ? 'Nothing matches' : 'This folder is empty'" :text="entries.length ? 'Try another search.' : 'Drop files here, or press Upload.'" />
        <Section v-else :title="crumbs.at(-1)?.name || 'All files'" :description="`${shown.length} ${shown.length === 1 ? 'item' : 'items'}`">
          <div class="divided">
            <Item v-for="e in shown" :key="e.name" size="sm" class="relative flex-nowrap px-2 py-1.5 hover:bg-accent/40">
              <ItemMedia><component :is="e.folder ? Folder : FileIcon" class="size-6" :class="e.folder ? 'text-shelf' : 'text-muted-foreground'" /></ItemMedia>
              <ItemContent class="min-w-0 gap-0">
                <ItemTitle class="text-base font-normal">
                  <button v-if="e.folder" type="button" class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50" @click="open(join(dir, e.name))">{{ e.name }}</button>
                  <span v-else class="wrap-anywhere">{{ e.name }}</span>
                </ItemTitle>
                <ItemDescription>{{ e.folder ? '' : sizeText(e.size) + ', ' }}{{ clock(e.at) }}</ItemDescription>
              </ItemContent>
              <ItemActions class="relative z-1 gap-0 sm:gap-1">
                <Button v-if="!e.folder" as="a" :href="downloadUrl(join(dir, e.name))" download size="icon" variant="ghost" :aria-label="`Download ${e.name}`"><Download /></Button>
                <Button size="icon" variant="ghost" :aria-label="`Rename ${e.name}`" @click="ask(e.name)"><Pencil /></Button>
                <Button size="icon" variant="ghost" :aria-label="`Delete ${e.name}`" @click="remove(e)"><Trash2 /></Button>
              </ItemActions>
            </Item>
          </div>
        </Section>
      </div>
      <p class="flex flex-wrap gap-x-5 gap-y-1 text-sm"><a :href="cloud.base + '/index.php/apps/files'" target="_blank" rel="noopener" class="underline underline-offset-4">Open Nextcloud</a><a :href="cloud.base + '/index.php/apps/contacts'" target="_blank" rel="noopener" class="underline underline-offset-4">Contacts</a></p>
    </template>

    <CloudDialog v-if="ui.dialog === 'cloud' && cloud" :model-value="cloud" @update:model-value="got" />
    <AppDialog v-if="naming" open :title="naming.old ? `Rename ${naming.old}` : 'New folder'" @close="naming = null">
      <form id="naming" novalidate @submit.prevent="saveName"><Field class="gap-1.5" :data-invalid="!!wrong || undefined"><FieldLabel for="file-name">Name</FieldLabel><Input id="file-name" v-model="name" autocomplete="off" :aria-invalid="!!wrong || undefined" /><FieldError v-if="wrong">{{ wrong }}</FieldError></Field></form>
      <template #footer><Button type="submit" form="naming">Save</Button><Button type="button" variant="secondary" @click="naming = null">Cancel</Button></template>
    </AppDialog>
  </div>
</template>
