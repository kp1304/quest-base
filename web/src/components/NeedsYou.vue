<script setup lang="ts">
// Everything that waits for you, from both sides, in one list. Each thing is here once, the most urgent first.
import { TriangleAlert } from '@lucide/vue'
import { computed } from 'vue'
import ItemRow from '@/components/ItemRow.vue'
import NeedRow from '@/components/NeedRow.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import type { Row } from '@/lib/model'
import { clock, dateOf, days, nudgeOf } from '@/lib/model'
import { area, goTo } from '@/lib/route'
import { needy, standbyLate, stopped } from '@/lib/servers'
import { app, coming, putOff, renew, unsorted } from '@/lib/store'

const near = (x: Row) => days(dateOf(x)) <= 7
const failing = computed(() => app.sick.filter(d => d.state === 'bad')), worn = computed(() => app.sick.filter(d => d.state !== 'bad'))
const now = computed(() => coming.value.filter(near)), rest = computed(() => coming.value.filter(x => !near(x)))
// Long lists are cut off, but never something you are being reminded of. What is left out is counted.
const SHOW = 4
const later = computed(() => rest.value.filter((x, i) => i < SHOW || nudgeOf(x)))
const down = computed(() => stopped.value.slice(0, SHOW))
const quiet = computed(() => !coming.value.length && !app.sick.length && !needy.value.length && !stopped.value.length && !standbyLate.value)
const groups = computed(() => [
  { name: 'Overdue, or this week', drives: failing.value, machines: [], items: now.value, more: 0, page: 'upkeep' as const },
  { name: 'Computers and drives', drives: worn.value, machines: needy.value, items: down.value, more: stopped.value.length - down.value.length, page: 'servers' as const },
  { name: 'Later this month', drives: [], machines: [], items: later.value, more: rest.value.length - later.value.length, page: 'upkeep' as const },
].filter(g => g.drives.length || g.machines.length || g.items.length))
</script>

<template>
  <Section title="Needs you">
    <template #action><Button variant="ghost" size="sm" @click="goTo('upkeep')">All upkeep</Button></template>
    <p v-if="quiet" class="px-2 py-3 text-muted-foreground">Nothing due in the next 30 days, on either side.</p>
    <div v-for="g in groups" :key="g.name" class="not-first:mt-4">
      <h3 class="px-2 text-sm font-bold text-muted-foreground">{{ g.name }}</h3>
      <div class="divided">
        <Item v-for="d in g.drives" :key="d.id" size="sm" class="px-2 py-1.5">
          <ItemContent class="min-w-48 gap-0 py-1">
            <ItemTitle class="text-base font-normal"><TriangleAlert class="size-5 shrink-0" :class="d.state === 'bad' ? 'text-destructive' : 'text-warning'" />{{ d.state === 'bad' ? `${d.name} is failing` : `Keep an eye on ${d.name}` }}</ItemTitle>
            <ItemDescription class="line-clamp-none">{{ d.state === 'bad' ? 'The disk itself says so. Copy what matters off it now, and replace it.' : 'The disk reports wear, damage or heat. Make sure what is on it has another copy.' }}</ItemDescription>
          </ItemContent>
          <ItemActions><Button size="sm" variant="secondary" @click="goTo('drives')">Open Drives</Button></ItemActions>
        </Item>
        <NeedRow v-for="m in g.machines" :key="m.id" :item="m" show-side />
        <div v-for="x in g.items" :key="x.id" class="border-t border-transparent">
          <ItemRow :item="x" show-side />
          <div v-if="nudgeOf(x)" class="flex flex-wrap gap-2 px-2 pb-3">
            <Button v-if="x.every || x.t === 'upkeep'" size="sm" :aria-label="`${x.t === 'upkeep' ? 'Mark done' : 'I renewed it'}: ${x.name}`" @click="renew(x.id)">{{ x.t === 'upkeep' ? 'Mark done' : 'I renewed it' }}</Button>
            <Button size="sm" variant="secondary" :aria-label="`Later: ${x.name}`" @click="putOff(x.id)">Later</Button>
          </div>
        </div>
      </div>
      <Button v-if="g.more" variant="ghost" size="sm" @click="goTo(g.page)">{{ g.more }} more</Button>
    </div>
    <Item v-if="standbyLate && app.standby" size="sm" class="mt-4 px-2">
      <ItemContent class="gap-0"><ItemTitle class="text-base font-normal"><TriangleAlert class="size-5 text-warning" />The standby has no new copy</ItemTitle><ItemDescription class="line-clamp-none">{{ app.standby.good ? `Its last good one is of ${clock(app.standby.good)}.` : 'It has no good copy yet.' }} {{ app.standby.error ? `It says: ${app.standby.error}.` : 'It may be off, or cannot reach this server.' }}</ItemDescription></ItemContent>
    </Item>
    <Item v-if="unsorted.length" size="sm" class="mt-4 bg-muted px-3">
      <ItemContent class="min-w-48 gap-0"><ItemTitle class="text-base font-normal">{{ unsorted.length }} {{ unsorted.length > 1 ? 'things are' : 'thing is' }} not sorted yet</ItemTitle><ItemDescription class="line-clamp-none">{{ area === 'work' ? 'They are only in Personal for now. Choose what belongs to work, and it moves here.' : 'They stay in Personal until you move them to work.' }}</ItemDescription></ItemContent>
      <ItemActions><Button size="sm" variant="secondary" @click="goTo('sort')">{{ area === 'work' ? 'Choose what is work' : 'Sort them' }}</Button></ItemActions>
    </Item>
  </Section>
</template>
