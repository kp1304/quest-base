<script setup lang="ts">
// The dashboard. It only shows things. Pressing one opens it.
import { computed } from 'vue'
import BossCard from '@/components/BossCard.vue'
import EmptyState from '@/components/EmptyState.vue'
import ItemRow from '@/components/ItemRow.vue'
import Section from '@/components/Section.vue'
import Shelf from '@/components/Shelf.vue'
import Skyline from '@/components/Skyline.vue'
import { Button } from '@/components/ui/button'
import { isDone, LINES, stateOf } from '@/lib/model'
import { goTo } from '@/lib/route'
import { gear, quests, services, upkeep } from '@/lib/store'

const GROUPS: [string, string[]][] = [['Computers', ['laptop', 'desktop', 'phone']], ['Servers', ['server']], ['At home', ['storage', 'network', 'screen', 'other']], ['Domains and licences', ['domain', 'license']]]
const shelves = computed(() => GROUPS.map(([title, kinds]) => ({ title, items: gear.value.filter(g => kinds.includes(g.kind)) })).filter(g => g.items.length))
const count = (s: string) => upkeep.value.filter(u => stateOf(u) === s).length
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
const headline = computed(() => !gear.value.length && !quests.value.length ? 'Your base is empty' : count('late') ? plural(count('late'), 'job is overdue', 'jobs are overdue') : count('soon') ? plural(count('soon'), 'job', 'jobs') + ' due this month' : 'All quiet at the base')
const line = (k: string) => quests.value.filter(q => q.line === k && !isDone(q))
const soon = computed(() => upkeep.value.filter(u => ['late', 'soon'].includes(stateOf(u))))
const down = computed(() => services.value.filter(s => s.state === 'stopped'))
const facts = computed(() => [plural(quests.value.filter(q => !isDone(q)).length, 'open quest', 'open quests'), plural(services.value.filter(s => s.state === 'running').length, 'service running', 'services running'), count('ask') && plural(count('ask'), 'reminder needs a date', 'reminders need a date')].filter(Boolean).join(', '))
const SHOW = 4
</script>

<template>
  <div class="grid gap-5">
    <section class="relative overflow-hidden rounded-2xl bg-hero p-4 sm:p-6">
      <Skyline />
      <div class="relative grid gap-5">
        <div :class="{ 'min-h-28 sm:min-h-32': shelves.length }">
          <h1 class="text-3xl font-bold text-balance drop-shadow-md sm:text-4xl">{{ headline }}</h1>
          <p class="mt-1 w-fit rounded-md bg-background/75 px-2 py-0.5">{{ facts }}</p>
        </div>
        <div v-if="shelves.length" class="flex flex-wrap gap-3"><Shelf v-for="s in shelves" :key="s.title" v-bind="s" /></div>
        <p v-else class="max-w-[44ch] pb-24">Press Add and type what you own, all in one go. It gets sorted onto the shelves here.</p>
      </div>
    </section>

    <BossCard v-if="line('main').length" :quest="line('main')[0]" />

    <div class="grid items-start gap-5 lg:grid-cols-2">
      <Section title="Needs attention">
        <template #action><Button variant="ghost" size="sm" @click="goTo('upkeep')">All reminders</Button></template>
        <div v-if="soon.length || down.length" class="divided"><ItemRow v-for="x in [...soon.slice(0, 6), ...down.slice(0, 4)]" :key="x.id" :item="x" /></div>
        <p v-else class="px-2 py-3 text-muted-foreground">Nothing due in the next 30 days.</p>
      </Section>
      <template v-for="(name, k) in LINES" :key="k">
        <Section v-if="k === 'main' ? line(k).length > 1 : line(k).length" :title="k === 'main' ? 'Next main quests' : name + 's'">
          <template #action><Button variant="ghost" size="sm" @click="goTo('quests', String(k))">{{ line(k).length > SHOW ? `All ${line(k).length}` : 'Open list' }}</Button></template>
          <div class="divided"><ItemRow v-for="x in (k === 'main' ? line(k).slice(1) : line(k)).slice(0, SHOW)" :key="x.id" :item="x" hide-line /></div>
        </Section>
      </template>
      <Section v-if="!quests.length" title="Quests"><EmptyState art="boss" title="Nothing to fight yet" text="Pick the one big thing that matters most, and give it a few steps." /></Section>
    </div>
  </div>
</template>
