<script setup lang="ts">
// The dashboard, from what is urgent to what is just there: how things are, what needs you with your
// quests and news, and the shelves. Pressing something opens it.
import { computed } from 'vue'
import FoldButton from '@/components/FoldButton.vue'
import Shelf from '@/components/Shelf.vue'
import Skyline from '@/components/Skyline.vue'
import Today from '@/components/Today.vue'
import { Button } from '@/components/ui/button'
import { isFolded } from '@/lib/folds'
import { isDone, stateOf } from '@/lib/model'
import { goTo } from '@/lib/route'
import { isSilent } from '@/lib/servers'
import { dated, gear as machines, isHere, quests as tasks, services as running } from '@/lib/store'

const gear = computed(() => machines.value.filter(isHere))
const quests = computed(() => tasks.value.filter(isHere))
const services = computed(() => running.value.filter(isHere))
const GROUPS: [string, string[]][] = [
  ['Computers', ['laptop', 'desktop', 'phone', 'tablet', 'watch']],
  ['Servers', ['server']],
  ['At home', ['storage', 'network', 'screen', 'television', 'console', 'printer', 'other']],
  ['Domains and licences', ['domain', 'license']],
]
const shelves = computed(() =>
  GROUPS.map(([title, kinds]) => ({ title, items: gear.value.filter(g => kinds.includes(g.kind)) })).filter(
    g => g.items.length,
  ),
)
const count = (s: string) => dated.value.filter(u => stateOf(u) === s).length
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
const headline = computed(() =>
  !gear.value.length && !quests.value.length
    ? 'Your base is empty'
    : count('late')
      ? plural(count('late'), 'thing is overdue', 'things are overdue')
      : count('soon')
        ? plural(count('soon'), 'thing', 'things') + ' due this month'
        : 'All quiet at the base',
)
const facts = computed(() =>
  [
    plural(quests.value.filter(q => !isDone(q)).length, 'open quest', 'open quests'),
    plural(
      services.value.filter(s => s.state === 'running' && s.kind !== 'cron' && !isSilent(s)).length,
      'service running',
      'services running',
    ),
    count('ask') && plural(count('ask'), 'item needs a date', 'items need a date'),
  ]
    .filter(Boolean)
    .join(', '),
)
</script>

<template>
  <div class="grid gap-5">
    <section class="relative overflow-hidden rounded-2xl bg-hero p-4 sm:p-6">
      <Skyline />
      <div class="relative min-h-28 sm:min-h-32">
        <h1 class="text-3xl font-bold text-balance drop-shadow-md sm:text-4xl">{{ headline }}</h1>
        <p class="mt-1 w-fit rounded-md bg-background/75 px-2 py-0.5">{{ facts }}</p>
        <p v-if="!shelves.length" class="mt-2 w-fit max-w-[44ch] rounded-md bg-background/75 px-2 py-0.5">
          Press Add and type what you own, all in one go. It gets sorted onto the shelves here.
        </p>
      </div>
    </section>
    <Today>
      <section v-if="shelves.length" class="grid gap-3 rounded-2xl bg-hero p-4 sm:p-6">
        <div class="flex items-center justify-between gap-3">
          <h2 class="text-lg font-bold"><FoldButton id="things">Your things</FoldButton></h2>
          <Button variant="ghost" size="sm" @click="goTo('gear')">All gear</Button>
        </div>
        <p v-if="isFolded('things')" class="text-sm">{{ plural(gear.length, 'thing', 'things') }}</p>
        <div v-else class="flex flex-wrap gap-3"><Shelf v-for="s in shelves" :key="s.title" v-bind="s" /></div>
      </section>
    </Today>
  </div>
</template>
