<script setup lang="ts">
// One contact: read it, or change it.
import { Mail, Pencil, Phone, Plus, Trash2, X } from '@lucide/vue'
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import type { Contact } from '@/lib/contacts'
import { cleanContact } from '@/lib/contacts'
import { AREAS, cap } from '@/lib/model'

const props = defineProps<{ contact: Contact; isNew: boolean; busy: boolean }>()
const emit = defineEmits<{ close: []; save: [c: Contact]; remove: [] }>()
const editing = ref(props.isNew)
const wrong = ref('')
const copy = (): Contact => {
  const c = JSON.parse(JSON.stringify(props.contact))
  if (!c.phones.length) c.phones.push({ v: '', label: '' })
  if (!c.emails.length) c.emails.push({ v: '', label: '' })
  return c
}
const d = ref(copy())
const LISTS = [
  ['phones', 'Phone', 'tel'],
  ['emails', 'Mail', 'email'],
] as const
const save = () => {
  const c = cleanContact(d.value)
  d.value.name.trim() && c ? emit('save', c) : (wrong.value = 'Give it a name first.')
}
</script>

<template>
  <AppDialog open :title="isNew ? 'New contact' : contact.name" :description="contact.org" @close="emit('close')">
    <form v-if="editing" id="contact" class="grid gap-4" novalidate autocomplete="off" @submit.prevent="save">
      <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
        ><FieldLabel for="c-name">Name</FieldLabel
        ><Input
          id="c-name"
          v-model="d.name"
          :aria-invalid="!!wrong || undefined"
          @update:model-value="wrong = ''"
        /><FieldError v-if="wrong">{{ wrong }}</FieldError></Field
      >
      <fieldset v-for="[k, l, t] in LISTS" :key="k" class="grid gap-2">
        <legend class="mb-1.5 text-sm font-medium">{{ l }}</legend>
        <div v-for="(w, i) in d[k]" :key="i" class="flex gap-2">
          <Input v-model="w.v" :type="t" :aria-label="`${l} ${i + 1}`" class="flex-1" /><Input
            v-model="w.label"
            :aria-label="`Kind of ${l.toLowerCase()} ${i + 1}`"
            placeholder="Kind"
            class="w-24"
          /><Button
            type="button"
            size="icon"
            variant="ghost"
            :aria-label="`Remove ${l.toLowerCase()} ${i + 1}`"
            @click="d[k].splice(i, 1)"
            ><X
          /></Button>
        </div>
        <Button type="button" size="sm" variant="secondary" class="w-fit" @click="d[k].push({ v: '', label: '' })"
          ><Plus />Add {{ l.toLowerCase() }}</Button
        >
      </fieldset>
      <div class="grid gap-4 sm:grid-cols-2">
        <Field class="gap-1.5"><FieldLabel for="c-org">Company</FieldLabel><Input id="c-org" v-model="d.org" /></Field>
        <Field class="gap-1.5"
          ><FieldLabel for="c-bday">Birthday</FieldLabel><Input id="c-bday" v-model="d.bday" placeholder="yyyy-mm-dd"
        /></Field>
      </div>
      <Field class="gap-1.5"
        ><FieldLabel for="c-area">Personal or work</FieldLabel
        ><NativeSelect id="c-area" v-model="d.area"
          ><option value="">Not sorted yet</option>
          <option v-for="(l, k) in AREAS" :key="k" :value="k">{{ l }}</option></NativeSelect
        ></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="c-address">Address</FieldLabel><Input id="c-address" v-model="d.address"
      /></Field>
      <Field class="gap-1.5"
        ><FieldLabel for="c-note">Notes</FieldLabel><Textarea id="c-note" v-model="d.note" class="max-h-48"
      /></Field>
    </form>
    <template v-else>
      <div v-for="[k, l] in LISTS" v-show="contact[k].length" :key="k" class="grid gap-3">
        <div v-for="w in contact[k]" :key="w.v" class="flex items-end gap-2">
          <CopyField class="min-w-0 flex-1" :label="w.label ? `${l}, ${w.label}` : l" :text="w.v" /><Button
            as="a"
            :href="k === 'phones' ? 'tel:' + w.v.replace(/[^+\d*#]/g, '') : 'mailto:' + encodeURIComponent(w.v)"
            variant="secondary"
            size="icon"
            class="size-10 pointer-coarse:size-11"
            :aria-label="`${k === 'phones' ? 'Call' : 'Mail'} ${w.v}`"
            ><component :is="k === 'phones' ? Phone : Mail"
          /></Button>
        </div>
      </div>
      <dl class="grid gap-3 text-sm">
        <div
          v-for="[l, v] in [
            ['Birthday', contact.bday.replace(/^--/, '')],
            ['Address', contact.address],
            ['Notes', contact.note],
          ].filter(x => x[1])"
          :key="l"
        >
          <dt class="text-muted-foreground">{{ l }}</dt>
          <dd class="text-base whitespace-pre-line wrap-anywhere">{{ v }}</dd>
        </div>
      </dl>
      <p v-if="contact.sources.length" class="flex flex-wrap items-center gap-1.5 text-sm text-muted-foreground">
        From <Badge v-for="s in contact.sources" :key="s" variant="secondary">{{ cap(s) }}</Badge>
      </p>
    </template>
    <template #footer>
      <template v-if="editing"
        ><Button type="submit" form="contact" :disabled="busy">Save</Button
        ><Button type="button" variant="secondary" @click="isNew ? emit('close') : ((d = copy()), (editing = false))"
          >Cancel</Button
        ><Button v-if="!isNew" type="button" variant="destructive" class="ml-auto" @click="emit('remove')"
          ><Trash2 />Delete</Button
        ></template
      >
      <template v-else
        ><Button type="button" @click="editing = true"><Pencil />Edit</Button
        ><Button type="button" variant="secondary" @click="emit('close')">Close</Button></template
      >
    </template>
  </AppDialog>
</template>
