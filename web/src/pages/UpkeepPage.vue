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
const groups = computed(() => GROUPS.map(([title, text, is]) => ({ title, text, rows: rows.value.filter(is) })).filter(g => g.rows.length))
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
    <Section v-for="g in groups" :key="g.title" :title="g.title" :description="g.text">
      <div class="divided"><ItemRow v-for="x in g.rows" :key="x.id" :item="x" tick picture /></div>
    </Section>
    <OtherSide :count="elsewhere" />
    <Card v-if="!groups.length && !elsewhere"><EmptyState art="cron" :title="dated.length ? 'Nothing matches' : 'Nothing to keep up yet'" :text="dated.length ? 'Try another filter or search.' : 'Add licences, domains, warranties and maintenance, and see them here in time.'" /></Card>
  </div>
</template>
