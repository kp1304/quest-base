<script setup lang="ts">
// One piece of hardware on its shelf.
import type { Part } from '@/lib/hardware'
import Art from '@/components/Art.vue'

defineProps<{ part: Part }>()
</script>

<template>
  <section class="overflow-hidden rounded-lg bg-muted">
    <div class="grid h-32 place-items-end justify-center border-b-2 border-shelf bg-spot px-3 pt-4">
      <Art
        drawn
        :name="part.art"
        :count="part.count"
        :level="part.level"
        class="max-h-28 w-full max-w-40"
        preserveAspectRatio="xMidYMax meet"
      />
    </div>
    <div class="grid gap-0.5 p-3 text-sm wrap-anywhere">
      <small class="text-xs text-muted-foreground">{{ part.label }}</small>
      <b class="text-base leading-tight">{{ part.name }}</b>
      <span
        v-if="part.slots"
        class="my-1 flex gap-1"
        :aria-label="`${part.slots.used} of ${part.slots.all} slots used`"
        role="img"
      >
        <i
          v-for="i in part.slots.all"
          :key="i"
          class="h-4 w-2 rounded-xs border border-input"
          :class="i <= part.slots.used && 'border-success bg-success'"
        />
      </span>
      <span v-for="l in part.lines" :key="l">{{ l }}</span>
    </div>
  </section>
</template>
