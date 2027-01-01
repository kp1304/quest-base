<script setup lang="ts">
// Bringing in the contacts of one phone or account at a time.
import { Cloud, FileUp, Loader2 } from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import type { Contacts, Follow } from '@/lib/contacts'
import { decode, findGroups, plan, readContacts, sendPhotos, takePhotos } from '@/lib/contacts'
import { AREAS, isMobile, uid } from '@/lib/model'
import { area } from '@/lib/route'
import { gear } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const props = defineProps<{
  contacts: Contacts
  follow?: Follow
  readNow: () => Promise<void>
  save: (save: Contacts, drop: string[], message: string) => Promise<boolean>
}>()
const emit = defineEmits<{ done: []; follow: [on: boolean] }>()
const source = ref('')
const error = ref('')
const busy = ref(false)
const cloud = ref(false)
const picker = ref<HTMLInputElement>()
const known = computed(() => [
  ...new Set([
    ...gear.value.filter(g => isMobile(g)).map(g => g.name),
    ...Object.values(props.contacts).flatMap(c => c.sources),
    'Gmail',
    'Outlook',
  ]),
])
onMounted(() =>
  api({ op: 'nc' }).then(
    c => {
      cloud.value = !!c.base
    },
    () => {},
  ),
)
const take = async (texts: string[], from: string) => {
  const pictures = new Map<string, string>()
  const incoming = texts.flatMap(t => readContacts(t, pictures))
  const p = plan(props.contacts, incoming, from, uid, area.value)
  const needed = new Set(Object.values(p.save).map(c => c.photo))
  await sendPhotos([...pictures].filter(([id]) => needed.has(id)))
  const twice = findGroups({ ...props.contacts, ...p.save }).length
  if (
    await props.save(
      p.save,
      [],
      `${p.fresh} new from ${from}${p.known ? `, ${p.known} were already here` : ''}. ${twice ? `${twice} possible ${twice > 1 ? 'duplicates' : 'duplicate'} to look at.` : 'No duplicates.'}`,
    )
  ) {
    emit('done')
    closeDialog()
  }
}
const fromCloud = async () => {
  const { text, photos } = await api({ op: 'contacts_nc' })
  await takePhotos(photos)
  await take([text], 'Nextcloud')
}
const run = async (what: () => Promise<void>) => {
  error.value = ''
  busy.value = true
  try {
    await what()
  } catch (x: any) {
    error.value = x.message
  } finally {
    busy.value = false
  }
}
const choose = () => {
  if (!source.value.trim()) error.value = 'Say first where these contacts come from.'
  else {
    error.value = ''
    picker.value?.click()
  }
}
const read = (e: Event) => {
  const i = e.target as HTMLInputElement
  const l = [...(i.files || [])]
  i.value = ''
  if (l.length) run(async () => take((await Promise.all(l.map(f => f.arrayBuffer()))).map(decode), source.value.trim()))
}
</script>

<template>
  <AppDialog
    open
    title="Import contacts"
    :description="`They go under ${AREAS[area]}. Do this once for each phone and each mail account. Nothing changes on the phone or in the account.`"
    @close="closeDialog"
  >
    <Field class="gap-1.5" :data-invalid="!!error || undefined">
      <FieldLabel for="source">Where they come from</FieldLabel>
      <Input
        id="source"
        v-model="source"
        list="sources"
        placeholder="My iPhone, or Gmail work"
        autocomplete="off"
        :aria-invalid="!!error || undefined"
      />
      <datalist id="sources"><option v-for="k in known" :key="k" :value="k" /></datalist>
      <div class="flex flex-wrap gap-2">
        <Button
          v-for="k in known.slice(0, 6)"
          :key="k"
          type="button"
          size="sm"
          variant="outline"
          :aria-pressed="source === k"
          @click="source = k"
          >{{ k }}</Button
        >
      </div>
      <FieldError v-if="error">{{ error }}</FieldError>
    </Field>
    <input
      ref="picker"
      type="file"
      multiple
      accept=".vcf,.vcard,.csv,text/vcard,text/x-vcard,text/csv"
      class="hidden"
      aria-label="Contacts file"
      @change="read"
    />
    <div class="flex flex-wrap gap-2">
      <Button type="button" :disabled="busy" @click="choose"
        ><component :is="busy ? Loader2 : FileUp" :class="busy && 'animate-spin'" />Choose the file</Button
      >
      <Button v-if="cloud && !follow?.can" type="button" variant="secondary" :disabled="busy" @click="run(fromCloud)"
        ><Cloud />Get them from Nextcloud</Button
      >
    </div>
    <section v-if="follow?.can" class="grid gap-3 border-t pt-4">
      <label class="flex items-start gap-3"
        ><Checkbox :model-value="follow.on" class="mt-1" @update:model-value="emit('follow', !!$event)" /><span
          class="min-w-0"
          >Read Nextcloud every day<span class="block text-sm text-muted-foreground"
            >New and changed contacts come in by themselves. Nothing changes in Nextcloud, and nobody is removed here
            without asking you.</span
          ></span
        ></label
      >
      <Button
        type="button"
        variant="secondary"
        class="w-fit"
        :disabled="busy"
        @click="
          run(async () => {
            await readNow()
            closeDialog()
          })
        "
        ><component :is="busy ? Loader2 : Cloud" :class="busy && 'animate-spin'" />Read Nextcloud now</Button
      >
    </section>
    <section class="grid gap-3 border-t pt-4 text-sm">
      <h3 class="text-base font-bold">How to get the file</h3>
      <p>
        <b>iPhone:</b> Contacts app, <b>Lists</b> at the top left, hold your finger on <b>All Contacts</b>, then
        <b>Export</b>. Save it to Files.
      </p>
      <p>
        <b>Android and Gmail:</b> open
        <a href="https://contacts.google.com" target="_blank" rel="noopener" class="underline underline-offset-4"
          >contacts.google.com</a
        >, tick one contact, choose <b>All</b>, then the three dots and <b>Export</b>, as vCard.
      </p>
      <p><b>Outlook:</b> People, then <b>Manage contacts</b> and <b>Export</b>.</p>
      <p class="text-muted-foreground">
        It reads .vcf and .csv files. Photos come along from a .vcf file when they are inside it. A .csv file has none.
      </p>
    </section>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
