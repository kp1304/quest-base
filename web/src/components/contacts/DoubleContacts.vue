<script setup lang="ts">
// People who are in the list more than once: merge them, or say that they are not the same.
import { GitMerge } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { NativeSelect } from '@/components/ui/native-select'
import type { Contacts, Group } from '@/lib/contacts'
import { merge } from '@/lib/contacts'
import { confirm } from '@/lib/ui'

/** `apply` saves and removes contacts, and offers to undo it. */
const props = defineProps<{
  all: Contacts
  groups: Group[]
  busy: boolean
  apply: (save: Contacts, drop: string[], message: string) => Promise<boolean>
}>()
/** Who you unticked: they are not merged with the others of their group. */
const leftOut = ref<Record<string, boolean>>({})
/** The name you chose for a group. */
const names = ref<Record<string, string>>({})
const showGroups = ref(20)
const key = (g: Group) => g.ids.join()
const chosen = (g: Group) => g.ids.filter(i => !leftOut.value[key(g) + i])
const mergeGroup = (g: Group) => {
  const l = chosen(g)
  return props.apply(
    {
      [l[0]]: merge(
        l.map(i => props.all[i]),
        names.value[key(g)],
      ),
    },
    l.slice(1),
    `Merged ${l.length} into ${names.value[key(g)] || merge(l.map(i => props.all[i])).name}.`,
  )
}
const split = (g: Group) =>
  props.apply(
    Object.fromEntries(
      g.ids.map(i => [
        i,
        { ...props.all[i], apart: [...new Set([...props.all[i].apart, ...g.ids.filter(x => x !== i)])] },
      ]),
    ),
    [],
    'They stay separate, and are not shown as duplicates again.',
  )
/** So clearly the same that they can be merged all at once. */
const certain = computed(() => props.groups.filter(g => g.sure && g.same))
const mergeCertain = async () => {
  const l = certain.value
  const drop = l.flatMap(g => g.ids.slice(1))
  if (
    await confirm({
      title: `Merge ${l.length} ${l.length > 1 ? 'groups' : 'group'}?`,
      text: 'Only those with the same name and the same number or mail address. Everything they have is kept in one contact, and you can undo it right after.',
      yes: 'Merge',
    })
  )
    props.apply(
      Object.fromEntries(l.map(g => [g.ids[0], merge(g.ids.map(i => props.all[i]))])),
      drop,
      `Merged ${l.length} ${l.length > 1 ? 'groups' : 'group'}.`,
    )
}
</script>

<template>
  <EmptyState
    v-if="!groups.length"
    art="phone"
    title="No duplicates"
    text="Nobody shares a number, a mail address or a name."
  />
  <div v-if="certain.length" class="flex flex-wrap items-center justify-between gap-3 rounded-lg border bg-card p-4">
    <p class="min-w-0 flex-1 basis-60">
      {{ certain.length }} {{ certain.length > 1 ? 'groups have' : 'group has' }} the same name and the same number or
      mail address.
    </p>
    <Button :disabled="busy" @click="mergeCertain"
      ><GitMerge />Merge {{ certain.length > 1 ? 'all of them' : 'it' }}</Button
    >
  </div>
  <div class="grid items-start gap-5 xl:grid-cols-2">
    <Section v-for="g in groups.slice(0, showGroups)" :key="key(g)" :title="g.why">
      <div class="divided">
        <label
          v-for="i in g.ids"
          :key="i"
          class="flex cursor-pointer items-start gap-3 rounded-md px-2 py-2 hover:bg-accent/40"
        >
          <Checkbox
            class="mt-1"
            :model-value="!leftOut[key(g) + i]"
            @update:model-value="leftOut[key(g) + i] = !$event"
          />
          <span class="min-w-0 flex-1 wrap-anywhere"
            >{{ all[i].name
            }}<span class="block text-sm text-muted-foreground">{{
              [...all[i].phones, ...all[i].emails].map(x => x.v).join(', ') || 'No number or mail address'
            }}</span
            ><span v-if="all[i].org" class="block text-sm text-muted-foreground">{{ all[i].org }}</span></span
          >
          <span class="flex max-w-2/5 flex-wrap justify-end gap-1"
            ><Badge v-for="s in all[i].sources" :key="s" variant="secondary">{{ s }}</Badge></span
          >
        </label>
      </div>
      <div class="mt-3 flex flex-wrap items-center gap-2 px-2">
        <Button size="sm" :disabled="busy || chosen(g).length < 2" @click="mergeGroup(g)"
          ><GitMerge />Merge {{ chosen(g).length }}</Button
        >
        <Button size="sm" variant="secondary" :disabled="busy" @click="split(g)">Not the same</Button>
        <div v-if="new Set(g.ids.map(i => all[i].name)).size > 1" class="w-full sm:ml-auto sm:w-56">
          <NativeSelect
            :model-value="names[key(g)] || merge(g.ids.map(i => all[i])).name"
            aria-label="Name to keep"
            @update:model-value="names[key(g)] = String($event)"
            ><option v-for="n in new Set(g.ids.map(i => all[i].name))" :key="n" :value="n">
              {{ n }}
            </option></NativeSelect
          >
        </div>
      </div>
    </Section>
  </div>
  <Button v-if="groups.length > showGroups" variant="secondary" class="mx-auto" @click="showGroups += 20"
    >Show more</Button
  >
</template>
