<script setup lang="ts">
// The main quest and how far along it is. The bar fills up with every finished step.
import { Check } from '@lucide/vue'
import type { Row } from '@/lib/model'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import Meter from '@/components/Meter.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { openItem } from '@/lib/route'

const props = defineProps<{ quest: Row }>()
const steps = computed((): { n: string; d: boolean }[] => props.quest.steps)
const done = computed(() => steps.value.filter(s => s.d).length)
// the last finished step, then the ones to come
const next = computed(() => {
  const i = steps.value.findIndex(s => !s.d)
  const from = i < 0 ? 0 : Math.max(0, i - 1)
  return steps.value.slice(from, from + 6)
})
const current = computed(() => steps.value.find(s => !s.d))
</script>

<template>
  <section
    class="@container relative grid content-center rounded-xl bg-quest p-4 text-quest-foreground transition-[filter] hover:brightness-110 sm:p-6"
  >
    <div class="grid items-center gap-x-6 gap-y-4 @lg:grid-cols-[10rem_1fr]">
      <Art name="quest" class="hidden h-30 w-40 @lg:block" />
      <div class="grid min-w-0 gap-2">
        <div class="flex items-center gap-4">
          <Art name="quest" class="h-15 w-20 shrink-0 @lg:hidden" />
          <div class="grid min-w-0 gap-1">
            <p class="flex flex-wrap items-center gap-2 text-sm">Main quest <StatusBadge :item="quest" /></p>
            <h2 class="text-xl leading-tight font-bold wrap-anywhere @lg:text-2xl">
              <button
                type="button"
                class="text-left outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring"
                @click="openItem(quest.id)"
              >
                {{ quest.name }}
              </button>
            </h2>
          </div>
        </div>
        <template v-if="steps.length">
          <div class="flex justify-between gap-3">
            <span>{{ current ? 'Progress' : 'All steps done. Open it to complete the quest.' }}</span><span
              class="shrink-0"
              >{{ done }} of {{ steps.length }} done</span
            >
          </div>
          <Meter :value="(done / steps.length) * 100" :segments="steps.length" label="Steps done" />
          <ul class="grid gap-x-6 gap-y-1 pt-1 @2xl:grid-cols-2 @5xl:grid-cols-3">
            <li
              v-for="(s, i) in next"
              :key="i"
              class="items-start gap-2"
              :class="[s === current ? 'flex font-bold' : 'hidden @2xl:flex', s.d && 'opacity-75']"
            >
              <span
                class="mt-0.5 grid size-5 shrink-0 place-items-center rounded-full border-2"
                :class="
                  s.d
                    ? 'border-success bg-success text-background'
                    : s === current
                      ? 'border-primary'
                      : 'border-current opacity-60'
                "
                ><Check v-if="s.d" class="size-3.5"
              /></span>
              <span class="wrap-anywhere"><span v-if="s === current">Next: </span>{{ s.n }}</span>
            </li>
          </ul>
        </template>
        <p v-else>No steps yet. Open it to add some.</p>
      </div>
    </div>
  </section>
</template>
