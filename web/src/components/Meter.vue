<script setup lang="ts">
// A bar with an optional number of segments: quest steps, disk space.
withDefaults(
  defineProps<{ value: number; segments?: number; label: string; tone?: 'primary' | 'shelf' | 'destructive' }>(),
  { segments: 1, tone: 'primary' },
)
</script>

<template>
  <div
    class="flex h-3.5 gap-0.5"
    role="meter"
    :aria-label="label"
    :aria-valuenow="Math.round(value)"
    aria-valuemin="0"
    aria-valuemax="100"
  >
    <span
      v-for="i in segments"
      :key="i"
      class="flex-1 overflow-hidden bg-black/35 first:rounded-l-sm last:rounded-r-sm"
    >
      <i
        class="block h-full transition-[width]"
        :class="{ primary: 'bg-primary', shelf: 'bg-shelf', destructive: 'bg-destructive' }[tone]"
        :style="{ width: Math.max(0, Math.min(100, value * segments - (i - 1) * 100)) + '%' }"
      />
    </span>
  </div>
</template>
