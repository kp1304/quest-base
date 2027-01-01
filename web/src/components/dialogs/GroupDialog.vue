<script setup lang="ts">
// A group of contacts: its name, and who is in it.
import { Trash2 } from '@lucide/vue'
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import ContactPhoto from '@/components/contacts/ContactPhoto.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import type { Contacts } from '@/lib/contacts'

/** Without a `group` it makes a new one. `apply` saves contacts, and offers to undo it. */
const props = defineProps<{
  group: string
  groups: string[]
  all: Contacts
  busy: boolean
  apply: (save: Contacts, drop: string[], message: string) => Promise<boolean>
}>()
const emit = defineEmits<{ close: []; done: [name: string] }>()
const name = ref(props.group)
const wrong = ref('')
const search = ref('')
const was = new Set(Object.keys(props.all).filter(i => props.all[i].groups.includes(props.group)))
const members = ref(new Set(was))
// Who was in it comes first, and stays there while you tick.
const people = Object.entries(props.all).sort(
  ([i, a], [j, b]) => +was.has(j) - +was.has(i) || a.name.localeCompare(b.name),
)
const found = computed(() => {
  const s = search.value.trim().toLowerCase()
  return people.filter(([, c]) => !s || `${c.name}\n${c.org}`.toLowerCase().includes(s))
})
const ROOM = 200
/** Everybody gets the group or loses it. Only who changes is saved. */
const put = async (to: string, who: Set<string>, message: string) => {
  const save: Contacts = {}
  for (const [i, c] of Object.entries(props.all)) {
    const groups = c.groups.filter(g => g !== props.group && g !== to)
    if (who.has(i)) groups.push(to)
    if (groups.length !== c.groups.length || groups.some(g => !c.groups.includes(g))) save[i] = { ...c, groups }
  }
  if (!Object.keys(save).length || (await props.apply(save, [], message))) emit('done', to)
}
const store = () => {
  const n = name.value.trim().slice(0, 80)
  const other = props.groups.find(g => g !== props.group && g.toLowerCase() === n.toLowerCase())
  if (!n) wrong.value = 'Give it a name first.'
  else if (other) wrong.value = `There is already a group ${other}.`
  else if (!members.value.size) wrong.value = 'Choose at least one person.'
  else put(n, members.value, `Saved the group ${n}.`)
}
const remove = () => put('', new Set(), `Removed the group ${props.group}. Its people are still here.`)
const flip = (i: string, on: boolean) => {
  wrong.value = ''
  on ? members.value.add(i) : members.value.delete(i)
}
</script>

<template>
  <AppDialog
    open
    :title="group || 'New group'"
    description="Groups you make or change here are kept in Quest base. Nextcloud and your phones keep theirs."
    @close="emit('close')"
  >
    <form id="group" class="grid gap-4" novalidate autocomplete="off" @submit.prevent="store">
      <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
        ><FieldLabel for="g-name">Name</FieldLabel
        ><Input
          id="g-name"
          v-model="name"
          placeholder="Family"
          :aria-invalid="!!wrong || undefined"
          @update:model-value="wrong = ''"
        /><FieldError v-if="wrong">{{ wrong }}</FieldError></Field
      >
      <fieldset class="grid gap-2">
        <legend class="mb-1.5 text-sm font-medium">People, {{ members.size }} chosen</legend>
        <Input v-model="search" type="search" placeholder="Search" aria-label="Search people" />
        <div class="max-h-72 overflow-y-auto rounded-lg border p-1">
          <label
            v-for="[i, c] in found.slice(0, ROOM)"
            :key="i"
            class="flex min-h-11 cursor-pointer items-center gap-3 rounded-md px-2 py-1 hover:bg-accent/40"
            ><Checkbox :model-value="members.has(i)" @update:model-value="flip(i, !!$event)" /><ContactPhoto
              :name="c.name"
              :photo="c.photo"
              class="size-8 text-sm"
            /><span class="min-w-0 wrap-anywhere">{{ c.name }}</span></label
          >
          <p v-if="!found.length" class="p-2 text-muted-foreground">Nobody matches.</p>
          <p v-if="found.length > ROOM" class="p-2 text-sm text-muted-foreground">
            And {{ found.length - ROOM }} more. Search to find them.
          </p>
        </div>
      </fieldset>
    </form>
    <template #footer>
      <Button type="submit" form="group" :disabled="busy">Save</Button>
      <Button type="button" variant="secondary" @click="emit('close')">Cancel</Button>
      <Button v-if="group" type="button" variant="destructive" class="ml-auto" :disabled="busy" @click="remove"
        ><Trash2 />Remove group</Button
      >
    </template>
  </AppDialog>
</template>
