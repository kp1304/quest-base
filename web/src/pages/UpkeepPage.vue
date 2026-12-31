<script setup lang="ts">
// Everything with a date: licences, domains, rented servers, maintenance, warranties and SSH keys.
import { Plus } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import ItemRow from '@/components/ItemRow.vue'
import KeyReminder from '@/components/KeyReminder.vue'
import OtherSide from '@/components/OtherSide.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import type { Row } from '@/lib/model'
import { dateOf, days, isTermed, stateOf } from '@/lib/model'
import { newItem, route, setFilter } from '@/lib/route'
import { dated as every, isHere, movable, moveRenewals, nameOf } from '@/lib/store'

const dated = computed(() => every.value.filter(isHere))
const kind = (x: Row) => x.t === 'asset' ? (['license', 'domain'].includes(x.kind) ? x.kind : 'rented') : x.t === 'key' ? 'key' : 'todo'
const KINDS: [string, string][] = [['todo', 'Reminders'], ['license', 'Licences'], ['domain', 'Domains'], ['rented', 'Rented'], ['key', 'SSH keys']]
const options = computed((): [string, string][] => [['all', 'All'], ...KINDS.filter(k => dated.value.some(x => kind(x) === k[0]))])
const filter = computed({ get: () => options.value.some(o => o[0] === route.filter) ? route.filter : 'all', set: setFilter }), search = ref('')
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  return dated.value.filter(x => (filter.value === 'all' || kind(x) === filter.value) && (!s || [x.name, x.note, x.where, nameOf(x.asset)].join(' ').toLowerCase().includes(s)))
})
const elsewhere = computed(() => { const s = search.value.trim().toLowerCase(); return s ? every.value.filter(x => !isHere(x) && [x.name, x.note, x.where, nameOf(x.asset)].join(' ').toLowerCase().includes(s)).length : 0 })
const over = (x: Row) => isTermed(x) && (x.term === 'perpetual' || (x.term === 'ends' && !!dateOf(x) && days(dateOf(x)) < -30))
const GROUPS: [string, string, (x: Row) => boolean][] = [
  ['Late', 'These dates have passed.', x => stateOf(x) === 'late'],
  ['In the next 30 days', '', x => stateOf(x) === 'soon'],
  ['Later', '', x => stateOf(x) === 'ok' && !over(x)],
  ['No date yet', 'Open one and fill in its date, so you hear about it in time.', x => stateOf(x) === 'ask'],
  ['Nothing to do', 'Perpetual, or ended.', over],
]
// Tasks get a tick. What you own for a while is not a task, so it is a list of its own.
const PARTS: [string, string, (x: Row) => boolean][] = [
  ['To do', 'Tick it when it is done. One that repeats comes back on its next date.', x => x.t === 'upkeep'],
  ['What runs out', 'Not tasks, so there is nothing to tick. When one needs you, it gets a button.', x => x.t !== 'upkeep'],
]
const parts = computed(() => PARTS.map(([title, text, is]) => {
  const mine = rows.value.filter(is)
  return { title, text, groups: GROUPS.map(([name, hint, fits]) => ({ name, hint, rows: mine.filter(fits) })).filter(g => g.rows.length) }
}).filter(p => p.groups.length))
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Upkeep" description="What you have, and when it needs you.">
      <Button variant="secondary" @click="newItem('asset', { kind: 'license' })"><Plus />Add licence</Button>
      <Button variant="secondary" @click="newItem('asset', { kind: 'domain' })"><Plus />Add domain</Button>
      <Button @click="newItem('upkeep')"><Plus />Add reminder</Button>
    </PageHeader>
    <Item v-if="movable.length" variant="outline" class="bg-card">
      <ItemContent><ItemTitle class="text-base">{{ movable.length }} {{ movable.length > 1 ? 'renewals are still reminders' : 'renewal is still a reminder' }}</ItemTitle><ItemDescription class="line-clamp-none">Move the date onto the domain, licence or server itself, so it is no longer a task. You can undo it.</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="moveRenewals">Move {{ movable.length > 1 ? 'them' : 'it' }}</Button></ItemActions>
    </Item>
    <KeyReminder />
    <FilterBar v-if="dated.length" v-model:filter="filter" v-model:search="search" :options="options" />
    <div class="@container"><div class="grid items-start gap-5" :class="parts.length > 1 && '@4xl:grid-cols-2'">
      <Section v-for="p in parts" :key="p.title" :title="p.title" :description="p.text">
        <div v-for="g in p.groups" :key="g.name" class="not-first:mt-5">
          <h3 class="px-2 font-bold">{{ g.name }}</h3>
          <p v-if="g.hint" class="px-2 text-sm text-muted-foreground">{{ g.hint }}</p>
          <div class="divided"><ItemRow v-for="x in g.rows" :key="x.id" :item="x" tick picture /></div>
        </div>
      </Section>
    </div></div>
    <OtherSide :count="elsewhere" />
    <Card v-if="!parts.length && !elsewhere"><EmptyState art="cron" :title="dated.length ? 'Nothing matches' : 'Nothing to keep up yet'" :text="dated.length ? 'Try another filter or search.' : 'Add licences, domains, warranties and maintenance, and see them here in time.'" /></Card>
  </div>
</template>
