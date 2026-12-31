<script setup lang="ts">
// The dashboard. It only shows things. Pressing one opens it.
import { ArrowLeftRight, Briefcase, CircleHelp, House, TriangleAlert } from '@lucide/vue'
import { computed } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import Section from '@/components/Section.vue'
import SideGroup from '@/components/SideGroup.vue'
import Shelf from '@/components/Shelf.vue'
import Skyline from '@/components/Skyline.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { isDone, stateOf } from '@/lib/model'
import { goTo } from '@/lib/route'
import { app, coming, dated, gear, quests, services, sideOf, unsorted } from '@/lib/store'

const GROUPS: [string, string[]][] = [['Computers', ['laptop', 'desktop', 'phone']], ['Servers', ['server']], ['At home', ['storage', 'network', 'screen', 'other']], ['Domains and licences', ['domain', 'license']]]
const shelves = computed(() => GROUPS.map(([title, kinds]) => ({ title, items: gear.value.filter(g => kinds.includes(g.kind)) })).filter(g => g.items.length))
const count = (s: string) => dated.value.filter(u => stateOf(u) === s).length
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
const headline = computed(() => !gear.value.length && !quests.value.length ? 'Your base is empty' : count('late') ? plural(count('late'), 'thing is overdue', 'things are overdue') : count('soon') ? plural(count('soon'), 'thing', 'things') + ' due this month' : 'All quiet at the base')
const facts = computed(() => [plural(quests.value.filter(q => !isDone(q)).length, 'open quest', 'open quests'), plural(services.value.filter(s => s.state === 'running').length, 'service running', 'services running'), count('ask') && plural(count('ask'), 'item needs a date', 'items need a date')].filter(Boolean).join(', '))
/* Personal and work next to each other, then what is on both sides or not sorted. A side with nothing to show is left out. */
const NAMES: Record<string, string> = { 'personal': 'Personal', 'work': 'Work', 'both': 'On both sides', '': 'Not sorted yet' }
const busy = (side: string) => [...quests.value.filter(q => !isDone(q)), ...coming.value, ...services.value.filter(s => s.state === 'stopped')].some(x => sideOf(x) === side)
const split = computed(() => ['personal', 'work'].some(a => [...quests.value, ...gear.value].some(x => sideOf(x) === a)))
const groups = computed(() => split.value ? Object.keys(NAMES).filter(g => ['personal', 'work'].includes(g) || busy(g)) : [''])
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

    <Item v-for="d in app.sick" :key="d.id" variant="outline" class="border-2 bg-card" :class="d.state === 'bad' ? 'border-destructive' : 'border-warning'" role="alert">
      <ItemContent><ItemTitle class="text-base"><TriangleAlert class="size-5" :class="d.state === 'bad' ? 'text-destructive' : 'text-warning'" />{{ d.state === 'bad' ? `${d.name} is failing` : `Keep an eye on ${d.name}` }}</ItemTitle><ItemDescription class="line-clamp-none">{{ d.state === 'bad' ? 'The disk itself says so. Copy what matters off it now, and replace it.' : 'The disk reports wear, damage or heat. Make sure what is on it has another copy.' }}</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="goTo('drives')">Open Drives</Button></ItemActions>
    </Item>
    <Item v-if="unsorted.length" variant="outline" class="bg-card">
      <ItemContent><ItemTitle class="text-base">{{ unsorted.length }} {{ unsorted.length > 1 ? 'things are' : 'thing is' }} not under personal or work yet</ItemTitle><ItemDescription class="line-clamp-none">Until then they show on both sides.</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="goTo('sort')">Sort them</Button></ItemActions>
    </Item>
    <div class="grid items-start gap-x-6 gap-y-8" :class="groups.length > 1 && 'xl:grid-cols-2'">
      <section v-for="g in groups" :key="g" class="grid min-w-0 gap-4" :class="!['personal', 'work'].includes(g) && 'xl:col-span-full'" :aria-label="NAMES[g]">
        <h2 v-if="groups.length > 1" class="flex items-center gap-2 text-2xl font-bold"><component :is="g === 'work' ? Briefcase : g === 'personal' ? House : g ? ArrowLeftRight : CircleHelp" class="size-6" />{{ NAMES[g] }}</h2>
        <SideGroup :side="g" />
      </section>
    </div>
    <Section v-if="!quests.length" title="Quests"><EmptyState art="quest" title="No quests yet" text="Pick the one big thing you want to finish, and give it a few steps." /></Section>
  </div>
</template>
