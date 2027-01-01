<script setup lang="ts">
// A link to install something, shaped like the badges app stores use, but in this app's own look.
import { Apple, Download, Play, Puzzle } from '@lucide/vue'

defineProps<{ href: string; icon: 'apple' | 'play' | 'browser' | 'download'; store: string; note: string }>()
const icons = { apple: Apple, play: Play, browser: Puzzle, download: Download }
</script>

<template>
  <a
    :href="href"
    target="_blank"
    rel="noopener"
    class="inline-flex min-h-14 items-center gap-3 rounded-lg border-2 border-primary bg-background py-2 pr-5 pl-4 text-foreground no-underline transition-colors outline-none hover:bg-primary hover:text-primary-foreground focus-visible:ring-3 focus-visible:ring-ring/50"
  >
    <component :is="icons[icon]" class="size-7 shrink-0" aria-hidden="true" />
    <span class="grid text-left leading-tight"
      ><span class="text-sm">{{ note }}</span
      ><span class="text-lg font-bold">{{ store }}</span></span
    >
  </a>
</template>
