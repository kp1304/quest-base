<script setup lang="ts">
// The dashboard. It only shows things. Pressing one opens it.
import { CalendarClock, TriangleAlert } from '@lucide/vue'
import { computed } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import Section from '@/components/Section.vue'
import Shelf from '@/components/Shelf.vue'
import Skyline from '@/components/Skyline.vue'
import Today from '@/components/Today.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { AREAS, clock, endOf, isDone, stateOf } from '@/lib/model'
import { area, goTo, openItem } from '@/lib/route'
import { standbyLate } from '@/lib/servers'
import { app, dated, gear as machines, isHere, nudges, putOff, quests as tasks, renew, services as running, sideOf, unsorted } from '@/lib/store'

const gear = computed(() => machines.value.filter(isHere)), quests = computed(() => tasks.value.filter(isHere)), services = computed(() => running.value.filter(isHere))
const GROUPS: [string, string[]][] = [['Computers', ['laptop', 'desktop', 'phone']], ['Servers', ['server']], ['At home', ['storage', 'network', 'screen', 'other']], ['Domains and licences', ['domain', 'license']]]
const shelves = computed(() => GROUPS.map(([title, kinds]) => ({ title, items: gear.value.filter(g => kinds.includes(g.kind)) })).filter(g => g.items.length))
const count = (s: string) => dated.value.filter(u => stateOf(u) === s).length
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
const headline = computed(() => !gear.value.length && !quests.value.length ? 'Your base is empty' : count('late') ? plural(count('late'), 'thing is overdue', 'things are overdue') : count('soon') ? plural(count('soon'), 'thing', 'things') + ' due this month' : 'All quiet at the base')
const facts = computed(() => [plural(quests.value.filter(q => !isDone(q)).length, 'open quest', 'open quests'), plural(services.value.filter(s => s.state === 'running').length, 'service running', 'services running'), count('ask') && plural(count('ask'), 'item needs a date', 'items need a date')].filter(Boolean).join(', '))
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

    <Item v-for="{ x, nudge } in nudges" :key="x.id" variant="outline" class="border-2 bg-card" :class="nudge.left <= 1 ? 'border-destructive' : 'border-warning'" role="alert">
      <ItemContent><ItemTitle class="flex-wrap text-base"><CalendarClock class="size-5" :class="nudge.left <= 1 ? 'text-destructive' : 'text-warning'" />{{ x.name }}{{ x.t === 'upkeep' ? ',' : nudge.left < 0 ? ' ended' : ' ends' }} {{ nudge.left < 0 ? `${-nudge.left} ${nudge.left === -1 ? 'day' : 'days'} ago` : nudge.left === 0 ? 'today' : nudge.left === 1 ? 'tomorrow' : `in ${nudge.left} days` }}<Badge v-if="!isHere(x)" variant="outline">{{ AREAS[sideOf(x)] }}</Badge></ItemTitle><ItemDescription class="line-clamp-none">{{ [x.due || endOf(x), x.where && `at ${x.where}`, x.t === 'asset' && 'extend it if you want to keep it'].filter(Boolean).join(', ') }}.</ItemDescription></ItemContent>
      <ItemActions class="flex-wrap"><Button v-if="x.every || x.t === 'upkeep'" size="sm" @click="renew(x.id)">{{ x.t === 'upkeep' ? 'Mark done' : 'I renewed it' }}</Button><Button size="sm" variant="secondary" @click="openItem(x.id)">Open</Button><Button size="sm" variant="ghost" :aria-label="`Later: ${x.name}`" @click="putOff(x.id)">Later</Button></ItemActions>
    </Item>
    <Item v-for="d in app.sick" :key="d.id" variant="outline" class="border-2 bg-card" :class="d.state === 'bad' ? 'border-destructive' : 'border-warning'" role="alert">
      <ItemContent><ItemTitle class="text-base"><TriangleAlert class="size-5" :class="d.state === 'bad' ? 'text-destructive' : 'text-warning'" />{{ d.state === 'bad' ? `${d.name} is failing` : `Keep an eye on ${d.name}` }}</ItemTitle><ItemDescription class="line-clamp-none">{{ d.state === 'bad' ? 'The disk itself says so. Copy what matters off it now, and replace it.' : 'The disk reports wear, damage or heat. Make sure what is on it has another copy.' }}</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="goTo('drives')">Open Drives</Button></ItemActions>
    </Item>
    <Item v-if="standbyLate && app.standby" variant="outline" class="border-2 border-warning bg-card" role="alert">
      <ItemContent><ItemTitle class="text-base"><TriangleAlert class="size-5 text-warning" />The standby has no new copy</ItemTitle><ItemDescription class="line-clamp-none">{{ app.standby.good ? `Its last good one is of ${clock(app.standby.good)}.` : 'It has no good copy yet.' }} {{ app.standby.error ? `It says: ${app.standby.error}.` : 'It may be off, or cannot reach this server.' }}</ItemDescription></ItemContent>
    </Item>
    <Item v-if="unsorted.length" variant="outline" class="bg-card">
      <ItemContent><ItemTitle class="text-base">{{ unsorted.length }} {{ unsorted.length > 1 ? 'things are' : 'thing is' }} not sorted yet</ItemTitle><ItemDescription class="line-clamp-none">{{ area === 'work' ? 'They are only in Personal for now. Choose what belongs to work, and it moves here.' : 'They stay in Personal until you move them to work.' }}</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="goTo('sort')">{{ area === 'work' ? 'Choose what is work' : 'Sort them' }}</Button></ItemActions>
    </Item>
    <Today />
    <Section v-if="!quests.length" title="Quests"><EmptyState art="quest" title="No quests yet" text="Pick the one big thing you want to finish, and give it a few steps." /></Section>
  </div>
</template>
