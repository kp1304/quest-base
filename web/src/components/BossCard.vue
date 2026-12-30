<script setup lang="ts">
// The main quest as a monster. Its health is the steps still open.
import type { Row } from '@/lib/model'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import Meter from '@/components/Meter.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { openItem } from '@/lib/route'

const props = defineProps<{ quest: Row }>()
const left = computed(() => props.quest.steps.filter((s: any) => !s.d))
</script>

<template>
  <section class="relative grid items-center gap-5 rounded-xl bg-boss p-5 text-boss-foreground transition-[filter] hover:brightness-110 sm:grid-cols-[11rem_1fr] sm:p-6">
    <Art name="boss" class="mx-auto h-28 w-40 sm:h-32" />
    <div class="grid gap-2">
      <p class="flex flex-wrap items-center gap-2 text-sm">Main quest <StatusBadge :item="quest" /></p>
      <h2 class="text-2xl leading-tight font-bold"><button type="button" class="text-left outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring" @click="openItem(quest.id)">{{ quest.name }}</button></h2>
      <template v-if="quest.steps.length">
        <div class="flex justify-between"><span>Monster health</span><span>{{ left.length }} of {{ quest.steps.length }}</span></div>
        <Meter :value="left.length / quest.steps.length * 100" :segments="quest.steps.length" label="Monster health" />
        <p>{{ left.length ? `Next: ${left[0].n}` : 'Defeated. Open it to complete the quest.' }}</p>
      </template>
      <p v-else>No steps yet. Open it to add some.</p>
    </div>
  </section>
</template>
