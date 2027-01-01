<script setup lang="ts">
// What is inside a computer, and how full its disks are.
import { computed } from 'vue'
import Meter from '@/components/Meter.vue'
import PartCard from '@/components/PartCard.vue'
import { partsOf, size } from '@/lib/hardware'

const props = defineProps<{ item: any; parts: ReturnType<typeof partsOf> }>()
const vols = computed(() =>
  (props.item.hw?.vols || []).filter((x: any) => x.gb).map((x: any) => ({ ...x, used: (1 - x.free / x.gb) * 100 })),
)
const virtual = computed(() =>
  (props.item.hw?.gpus || [])
    .filter((g: any) => g.virtual)
    .map((g: any) => g.name)
    .join(', '),
)
</script>

<template>
  <section v-if="parts.length" class="grid gap-3">
    <h3 class="text-lg font-bold">Inside</h3>
    <div class="grid grid-cols-2 gap-3 md:grid-cols-3 2xl:grid-cols-5">
      <PartCard v-for="(p, i) in parts" :key="i" :part="p" />
    </div>
    <p v-if="virtual" class="text-sm text-muted-foreground">Virtual display, not a real card: {{ virtual }}</p>
  </section>
  <section v-if="vols.length" class="grid gap-3">
    <h3 class="text-lg font-bold">Space used</h3>
    <div v-for="x in vols" :key="x.name" class="grid gap-1 text-sm">
      <div class="flex justify-between gap-3">
        <span class="wrap-anywhere">{{ x.name }}</span><span class="shrink-0"
          >{{ size(x.free) }} free of {{ size(x.gb) }}</span
        >
      </div>
      <Meter :value="x.used" :label="`${x.name} used`" :tone="x.used >= 90 ? 'destructive' : 'shelf'" />
    </div>
  </section>
</template>
