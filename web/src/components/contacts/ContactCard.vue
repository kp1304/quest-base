<script setup lang="ts">
// One person in the list: press it for everything, or call and mail right away.
import { Mail, Phone } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import type { Contact } from '@/lib/contacts'

defineProps<{ contact: Contact }>()
const emit = defineEmits<{ open: [] }>()
const first = (n: string) => ([...n.replace(/[^\p{L}\p{N}]/gu, '')][0] || '?').toUpperCase()
</script>

<template>
  <div class="relative flex items-center gap-3 rounded-lg border bg-card p-3 hover:bg-accent/40">
    <span
      class="grid size-11 shrink-0 place-items-center rounded-full bg-secondary text-lg font-bold text-secondary-foreground"
      aria-hidden="true"
      >{{ first(contact.name) }}</span
    >
    <span class="min-w-0 flex-1"
      ><button
        type="button"
        class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-lg focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
        @click="emit('open')"
      >
        {{ contact.name }}</button
      ><span class="block text-sm text-muted-foreground wrap-anywhere">{{
        contact.phones[0]?.v || contact.emails[0]?.v || contact.org || 'No number'
      }}</span></span
    >
    <span class="relative z-1 flex">
      <Button
        v-if="contact.phones[0]"
        as="a"
        :href="'tel:' + contact.phones[0].v.replace(/[^+\d*#]/g, '')"
        size="icon"
        variant="ghost"
        :aria-label="`Call ${contact.name}`"
        ><Phone
      /></Button>
      <Button
        v-if="contact.emails[0]"
        as="a"
        :href="'mailto:' + encodeURIComponent(contact.emails[0].v)"
        size="icon"
        variant="ghost"
        :aria-label="`Mail ${contact.name}`"
        ><Mail
      /></Button>
    </span>
  </div>
</template>
