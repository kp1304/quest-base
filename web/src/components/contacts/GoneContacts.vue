<script setup lang="ts">
// People who are no longer in Nextcloud. They stay here until you choose.
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import type { Contact, Contacts } from '@/lib/contacts'
import { SOURCE } from '@/lib/contacts'

/** `apply` saves and removes contacts, and offers to undo it. */
const props = defineProps<{
  gone: [string, Contact][]
  busy: boolean
  apply: (save: Contacts, drop: string[], message: string) => Promise<boolean>
}>()
const keepGone = (l: [string, Contact][]) =>
  props.apply(
    Object.fromEntries(
      l.map(([i, c]) => [i, { ...c, left: false, nc: [], sources: c.sources.filter(x => x !== SOURCE) }]),
    ),
    [],
    l.length > 1 ? `Kept ${l.length} contacts here.` : `Kept ${l[0][1].name} here.`,
  )
const dropGone = (l: [string, Contact][]) =>
  props.apply(
    {},
    l.map(([i]) => i),
    l.length > 1 ? `Removed ${l.length} contacts.` : `Removed ${l[0][1].name}.`,
  )
</script>

<template>
  <Section title="Gone from Nextcloud">
    <p class="px-2 text-sm text-muted-foreground">
      They were deleted there, or on a phone. Choose what happens to them here.
    </p>
    <div class="divided mt-2">
      <div v-for="[i, c] in gone" :key="i" class="flex flex-wrap items-center gap-3 px-2 py-2">
        <span class="min-w-0 flex-1 basis-48 wrap-anywhere"
          >{{ c.name
          }}<span class="block text-sm text-muted-foreground">{{
            [...c.phones, ...c.emails].map(x => x.v).join(', ') || 'No number or mail address'
          }}</span></span
        >
        <span class="flex gap-2"
          ><Button
            size="sm"
            variant="secondary"
            :disabled="busy"
            :aria-label="`Keep ${c.name}`"
            @click="keepGone([[i, c]])"
            >Keep</Button
          ><Button
            size="sm"
            variant="secondary"
            :disabled="busy"
            :aria-label="`Remove ${c.name}`"
            @click="dropGone([[i, c]])"
            >Remove</Button
          ></span
        >
      </div>
    </div>
    <div v-if="gone.length > 1" class="mt-3 flex flex-wrap gap-2 px-2">
      <Button size="sm" variant="secondary" :disabled="busy" @click="keepGone(gone)">Keep all</Button
      ><Button size="sm" variant="secondary" :disabled="busy" @click="dropGone(gone)">Remove all</Button>
    </div>
  </Section>
</template>
