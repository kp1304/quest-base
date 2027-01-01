<script setup lang="ts">
import { Check } from '@lucide/vue'

defineProps<{ done?: boolean; label: string }>()
</script>

<template>
  <button
    type="button"
    :aria-label="label"
    class="group/done grid size-11 shrink-0 place-items-center rounded-md outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
  >
    <span
      class="grid size-6 place-items-center rounded-md border-2 border-input text-success transition-colors group-hover/done:border-success group-hover/done:bg-success/15"
      :class="done && 'border-success bg-success/15'"
    >
      <Check
        class="size-4 transition-opacity"
        :class="done ? 'opacity-100' : 'opacity-0 group-hover/done:opacity-60'"
      />
    </span>
  </button>
</template>
