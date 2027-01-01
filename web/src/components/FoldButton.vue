<script setup lang="ts">
// A title you press to fold or unfold what is below it.
import { ChevronDown } from '@lucide/vue'
import { flipFold, isFolded } from '@/lib/folds'

defineProps<{ id: string }>()
</script>

<template>
  <button
    type="button"
    class="-mx-1 flex min-h-9 items-center gap-1.5 rounded-md px-1 text-left outline-none hover:underline focus-visible:ring-3 focus-visible:ring-ring"
    :aria-expanded="!isFolded(id)"
    @click="flipFold(id)"
  >
    <ChevronDown
      class="size-5 shrink-0 transition-transform"
      :class="isFolded(id) && '-rotate-90'"
      aria-hidden="true"
    /><slot />
  </button>
</template>
