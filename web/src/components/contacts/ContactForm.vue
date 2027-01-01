<script setup lang="ts">
// Changing one contact. Details that are not filled in stay out of sight until you ask for them.
import { ImagePlus, Plus, X } from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import ContactPhoto from '@/components/contacts/ContactPhoto.vue'
import PhotoEditor from '@/components/contacts/PhotoEditor.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import type { Address, Contact, Text, WayList } from '@/lib/contacts'
import { cleanContact, NAME_PARTS, sendPhoto } from '@/lib/contacts'
import { AREAS, uid } from '@/lib/model'

/** `groups` are the ones that exist already. */
const props = defineProps<{ contact: Contact; groups: string[] }>()
const emit = defineEmits<{ save: [c: Contact] }>()
const copy = (): Contact => {
  const c = JSON.parse(JSON.stringify(props.contact))
  for (const k of ['phones', 'emails'] as const) if (!c[k].length) c[k].push({ v: '', label: '' })
  return c
}
const d = ref(copy())
const wrong = ref('')
// The Edit button is at the bottom of a long contact, and the form starts with the photo and the name.
const form = ref<HTMLFormElement>()
onMounted(() => form.value?.closest('[role=dialog]')?.scrollTo(0, 0))

/* what there is to fill in */
const LISTS: [WayList, string, string, string[]][] = [
  ['phones', 'Phone', 'tel', ['mobile', 'home', 'work', 'main', 'fax', 'other']],
  ['emails', 'Mail', 'email', ['home', 'work', 'other']],
  ['urls', 'Website', 'url', ['home', 'work', 'blog']],
  ['chats', 'Chat or social', 'text', ['whatsapp', 'telegram', 'signal', 'instagram', 'facebook', 'linkedin']],
  ['related', 'Related person', 'text', ['partner', 'parent', 'child', 'sibling', 'friend', 'manager', 'assistant']],
]
const BOXES: [Text, string, string?][] = [
  ['org', 'Company'],
  ['title', 'Job title'],
  ['dept', 'Department'],
  ['role', 'Role'],
  ['nick', 'Nickname'],
  ['bday', 'Birthday', 'yyyy-mm-dd'],
  ['anniversary', 'Anniversary', 'yyyy-mm-dd'],
  ['gender', 'Gender'],
  ['lang', 'Language'],
  ['zone', 'Time zone', 'Asia/Jakarta'],
]
const PARTS: Record<(typeof NAME_PARTS)[number], string> = {
  prefix: 'Before the name',
  first: 'First name',
  middle: 'Middle name',
  last: 'Last name',
  suffix: 'After the name',
}
const PLACE: [keyof Address, string][] = [
  ['street', 'Street'],
  ['city', 'City'],
  ['region', 'Province'],
  ['zip', 'Postal code'],
  ['country', 'Country'],
]
/** What is on the form: these always, and whatever has something in it. */
const shown = ref(
  new Set<string>([
    'phones',
    'emails',
    'org',
    'title',
    'bday',
    ...[...LISTS, ...BOXES].map(x => x[0]).filter(k => d.value[k].length),
    ...(d.value.addresses.length ? ['addresses'] : []),
    ...(NAME_PARTS.some(k => d.value[k]) ? ['parts'] : []),
  ]),
)
const hidden = computed(() =>
  (
    [
      ['parts', 'Name in pieces'],
      ...BOXES.map(([k, l]) => [k, l]),
      ['addresses', 'Address'],
      ...LISTS.map(([k, l]) => [k, l]),
    ] as [string, string][]
  ).filter(([k]) => !shown.value.has(k)),
)
const addPlace = () => d.value.addresses.push({ label: '', street: '', city: '', region: '', zip: '', country: '' })
const show = (k: string) => {
  shown.value.add(k)
  if (k === 'addresses') addPlace()
  else if (LISTS.some(l => l[0] === k)) d.value[k as WayList].push({ v: '', label: '' })
}

/* groups */
const newGroup = ref('')
const allGroups = computed(() => [...new Set([...props.groups, ...d.value.groups])].sort((a, b) => a.localeCompare(b)))
const flip = (g: string) => {
  d.value.groups = d.value.groups.includes(g) ? d.value.groups.filter(x => x !== g) : [...d.value.groups, g]
}
const addGroup = () => {
  const g = newGroup.value.trim()
  const known = allGroups.value.find(x => x.toLowerCase() === g.toLowerCase()) || g
  if (g && !d.value.groups.includes(known)) d.value.groups.push(known)
  newGroup.value = ''
}

/* the photo */
const picker = ref<HTMLInputElement>()
const picture = ref<ImageBitmap>()
const editor = ref<InstanceType<typeof PhotoEditor>>()
const photoWrong = ref('')
const choose = async (e: Event) => {
  const i = e.target as HTMLInputElement
  const f = i.files?.[0]
  i.value = ''
  if (!f) return
  photoWrong.value = ''
  try {
    picture.value = await createImageBitmap(f)
  } catch {
    photoWrong.value = 'This browser cannot open that picture. Try a JPEG or PNG.'
  }
}
const noPhoto = () => {
  picture.value = undefined
  d.value.photo = ''
}

const saving = ref(false)
const save = async () => {
  if (saving.value) return
  addGroup()
  const was = props.contact
  const changed = NAME_PARTS.some(k => d.value[k] !== was[k])
  const name = d.value.name.trim()
  // The name and its pieces say the same. The one you changed counts.
  if (changed && (name === was.name || !name))
    d.value.name = NAME_PARTS.map(k => d.value[k].trim())
      .filter(Boolean)
      .join(' ')
  else if (!changed && name !== was.name) for (const k of NAME_PARTS) d.value[k] = ''
  const c = cleanContact(d.value)
  if (!d.value.name.trim() || !c) {
    wrong.value = 'Give it a name first.'
    return
  }
  saving.value = true
  try {
    if (picture.value && editor.value) {
      c.photo = 'p' + uid()
      await sendPhoto(c.photo, editor.value.data())
    }
    emit('save', c)
  } catch (x: any) {
    photoWrong.value = `The photo was not saved: ${x.message}`
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <form id="contact" ref="form" class="grid gap-4" novalidate autocomplete="off" @submit.prevent="save">
    <div class="grid justify-items-center gap-3">
      <PhotoEditor v-if="picture" :key="String(picture.width) + picture.height" ref="editor" :picture="picture" />
      <ContactPhoto v-else :name="d.name" :photo="d.photo" class="size-24 text-4xl" />
      <input ref="picker" type="file" accept="image/*" class="hidden" aria-label="Photo file" @change="choose" />
      <div class="flex flex-wrap justify-center gap-2">
        <Button type="button" size="sm" variant="secondary" @click="picker?.click()"
          ><ImagePlus />{{ picture || d.photo ? 'Change photo' : 'Add photo' }}</Button
        ><Button v-if="picture || d.photo" type="button" size="sm" variant="secondary" @click="noPhoto"
          ><X />Remove photo</Button
        >
      </div>
      <FieldError v-if="photoWrong">{{ photoWrong }}</FieldError>
      <p class="text-center text-sm text-balance text-muted-foreground">
        What you change here, photos too, is kept in Quest base. It is not sent to Nextcloud or your phone.
      </p>
    </div>
    <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
      ><FieldLabel for="c-name">Name</FieldLabel
      ><Input
        id="c-name"
        v-model="d.name"
        :aria-invalid="!!wrong || undefined"
        @update:model-value="wrong = ''"
      /><FieldError v-if="wrong">{{ wrong }}</FieldError></Field
    >
    <div v-if="shown.has('parts')" class="grid gap-4 sm:grid-cols-2">
      <Field v-for="k in NAME_PARTS" :key="k" class="gap-1.5"
        ><FieldLabel :for="'c-' + k">{{ PARTS[k] }}</FieldLabel
        ><Input :id="'c-' + k" v-model="d[k]"
      /></Field>
    </div>
    <template v-for="[k, l, t, kinds] in LISTS" :key="k">
      <fieldset v-if="shown.has(k)" class="grid gap-2">
        <legend class="mb-1.5 text-sm font-medium">{{ l }}</legend>
        <datalist :id="'kinds-' + k"><option v-for="x in kinds" :key="x" :value="x" /></datalist>
        <div v-for="(w, i) in d[k]" :key="i" class="flex gap-2">
          <Input v-model="w.v" :type="t" :aria-label="`${l} ${i + 1}`" class="flex-1" /><Input
            v-model="w.label"
            :list="'kinds-' + k"
            :aria-label="`Kind of ${l.toLowerCase()} ${i + 1}`"
            placeholder="Kind"
            class="w-28"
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
    </template>
    <fieldset v-if="shown.has('addresses')" class="grid gap-3">
      <legend class="mb-1.5 text-sm font-medium">Address</legend>
      <datalist id="kinds-addresses">
        <option value="home" />
        <option value="work" />
      </datalist>
      <div v-for="(a, i) in d.addresses" :key="i" class="grid grid-cols-2 gap-2 rounded-lg border p-3">
        <div class="col-span-2 flex gap-2">
          <Input
            v-model="a.label"
            list="kinds-addresses"
            :aria-label="`Kind of address ${i + 1}`"
            placeholder="Kind, such as home"
            class="flex-1"
          /><Button
            type="button"
            size="icon"
            variant="ghost"
            :aria-label="`Remove address ${i + 1}`"
            @click="d.addresses.splice(i, 1)"
            ><X
          /></Button>
        </div>
        <Input
          v-for="[k, l] in PLACE"
          :key="k"
          v-model="a[k]"
          :placeholder="l"
          :aria-label="`${l} of address ${i + 1}`"
          :class="k === 'street' && 'col-span-2'"
        />
      </div>
      <Button type="button" size="sm" variant="secondary" class="w-fit" @click="addPlace"><Plus />Add address</Button>
    </fieldset>
    <div class="grid gap-4 sm:grid-cols-2">
      <template v-for="[k, l, hint] in BOXES" :key="k">
        <Field v-if="shown.has(k)" class="gap-1.5"
          ><FieldLabel :for="'c-' + k">{{ l }}</FieldLabel
          ><NativeSelect v-if="k === 'gender'" id="c-gender" v-model="d.gender"
            ><option value="">Not said</option>
            <option v-for="g in ['Male', 'Female', 'Other']" :key="g">{{ g }}</option></NativeSelect
          ><Input v-else :id="'c-' + k" v-model="d[k]" :placeholder="hint"
        /></Field>
      </template>
      <Field class="gap-1.5"
        ><FieldLabel for="c-area">Personal or work</FieldLabel
        ><NativeSelect id="c-area" v-model="d.area"
          ><option value="">Not sorted yet</option>
          <option v-for="(l, k) in AREAS" :key="k" :value="k">{{ l }}</option></NativeSelect
        ></Field
      >
    </div>
    <fieldset class="grid gap-2">
      <legend class="mb-1.5 text-sm font-medium">Groups</legend>
      <div v-if="allGroups.length" class="flex flex-wrap gap-2">
        <Button
          v-for="g in allGroups"
          :key="g"
          type="button"
          size="sm"
          :variant="d.groups.includes(g) ? 'default' : 'outline'"
          :aria-pressed="d.groups.includes(g)"
          @click="flip(g)"
          >{{ g }}</Button
        >
      </div>
      <div class="flex gap-2">
        <Input
          v-model="newGroup"
          aria-label="New group"
          placeholder="New group"
          class="flex-1"
          @keydown.enter.prevent="addGroup"
        /><Button type="button" variant="secondary" :disabled="!newGroup.trim()" @click="addGroup"><Plus />Add</Button>
      </div>
    </fieldset>
    <Field class="gap-1.5"
      ><FieldLabel for="c-note">Notes</FieldLabel><Textarea id="c-note" v-model="d.note" class="max-h-48"
    /></Field>
    <Field v-if="hidden.length" class="gap-1.5"
      ><FieldLabel for="c-more">More details</FieldLabel
      ><NativeSelect id="c-more" model-value="" @update:model-value="show(String($event))"
        ><option value="" disabled>Choose what to add</option>
        <option v-for="[k, l] in hidden" :key="k" :value="k">{{ l }}</option></NativeSelect
      ></Field
    >
  </form>
</template>
