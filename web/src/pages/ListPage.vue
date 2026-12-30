<script setup lang="ts">
// Quests, gear, reminders and keys share this page. Only the settings below differ.
import { Link, Plus, Smartphone } from '@lucide/vue'
import { computed, ref, watch } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import GearCard from '@/components/GearCard.vue'
import ItemRow from '@/components/ItemRow.vue'
import PageHeader from '@/components/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import type { Row } from '@/lib/model'
import { cap, isDone, KINDS, LINES, stateOf } from '@/lib/model'
import { isPhone, myPhone } from '@/lib/phone'
import { newItem, route, setFilter } from '@/lib/route'
import { app, gear, keys, licences, movable, moveRenewals, nameOf, quests, upkeep } from '@/lib/store'
import { openDialog } from '@/lib/ui'

interface List { title: string, type: string, add: string, art: string, empty: string, rows: () => Row[], filters: () => [string, string][], match: (x: Row, f: string) => boolean, tick?: boolean, cards?: boolean, preset?: Record<string, any> }
const things = computed(() => gear.value.filter(g => !['domain', 'license'].includes(g.kind)))
const LISTS: Record<string, List> = {
  quests: { title: 'Quests', type: 'quest', add: 'Add quest', art: 'quest', empty: 'Pick the one big thing you want to finish, and give it a few steps.', tick: true, rows: () => quests.value, filters: () => [['all', 'Open'], ...Object.keys(LINES).map((k): [string, string] => [k, cap(k)]), ['done', 'Completed']], match: (x, f) => f === 'done' ? isDone(x) : !isDone(x) && (f === 'all' || x.line === f) || (f === 'daily' && x.line === 'daily') },
  gear: { title: 'Gear', type: 'asset', add: 'Add gear', art: 'desktop', empty: 'Add what you own, or connect a computer and let it fill itself in.', cards: true, rows: () => things.value, filters: () => [['all', 'All'], ...KINDS.filter(k => things.value.some(g => g.kind === k)).map((k): [string, string] => [k, cap(k)])], match: (x, f) => f === 'all' || x.kind === f },
  licences: { title: 'Licences and domains', type: 'asset', add: 'Add licence', preset: { kind: 'license' }, art: 'license', empty: 'Add a licence, domain or rented server, with the date it runs until. Or mark it as perpetual.', rows: () => licences.value, filters: () => [['all', 'All'], ['domain', 'Domains'], ['license', 'Licences'], ['server', 'Servers'], ['perpetual', 'Perpetual'], ['ask', 'No date']], match: (x, f) => f === 'all' || (f === 'perpetual' ? x.term === f : f === 'ask' ? stateOf(x) === 'ask' : x.kind === f) },
  upkeep: { title: 'Upkeep', type: 'upkeep', add: 'Add reminder', art: 'cron', empty: 'Add maintenance and warranties, and see them here in time.', tick: true, rows: () => upkeep.value, filters: () => [['all', 'All'], ['maintenance', 'Maintenance'], ['renewal', 'Renewal'], ['ask', 'No date']], match: (x, f) => f === 'all' || (f === 'ask' ? !x.due : x.kind === f) },
  keys: { title: 'SSH keys', type: 'key', add: 'Add key', art: 'license', empty: 'Add the one line inside a .pub file, or connect a computer to collect them all.', rows: () => keys.value, filters: () => [], match: () => true },
}
const list = computed(() => LISTS[route.page] || LISTS.quests)
const search = ref('')
watch(() => route.page, () => search.value = '')
const filter = computed({ get: () => list.value.filters().some(f => f[0] === route.filter) ? route.filter : 'all', set: setFilter })
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  return list.value.rows().filter(x => list.value.match(x, filter.value) && (!s || [x.name, x.note, x.where, x.host, x.pub, ...Object.values(x.spec || {}), nameOf(x.asset)].join(' ').toLowerCase().includes(s)))
})
const add = () => newItem(list.value.type, route.page === 'quests' && LINES[filter.value] ? { line: filter.value } : route.page === 'gear' && KINDS.includes(filter.value) ? { kind: filter.value } : list.value.preset || {})
</script>

<template>
  <div class="grid gap-5">
    <PageHeader :title="list.title">
      <Button v-if="route.page === 'gear' && isPhone()" variant="secondary" @click="openDialog('phone')"><Smartphone />{{ app.items[myPhone()] ? 'Update this phone' : 'Add this phone' }}</Button>
      <Button v-if="route.page === 'keys' && app.mode === 'server'" variant="secondary" @click="openDialog('ssh')"><Link />Connect devices</Button>
      <Button v-if="route.page === 'licences'" variant="secondary" @click="newItem('asset', { kind: 'domain' })"><Plus />Add domain</Button>
      <Button @click="add"><Plus />{{ list.add }}</Button>
    </PageHeader>
    <Item v-if="['licences', 'upkeep'].includes(route.page) && movable.length" variant="outline" class="bg-card">
      <ItemContent><ItemTitle class="text-base">{{ movable.length }} {{ movable.length > 1 ? 'renewals are still reminders' : 'renewal is still a reminder' }}</ItemTitle><ItemDescription class="line-clamp-none">Move the date onto the domain, licence or server itself, so it is no longer a task. You can undo it.</ItemDescription></ItemContent>
      <ItemActions><Button variant="secondary" @click="moveRenewals">Move {{ movable.length > 1 ? 'them' : 'it' }}</Button></ItemActions>
    </Item>
    <FilterBar v-if="list.rows().length" v-model:filter="filter" v-model:search="search" :options="list.filters()" />
    <div v-if="list.cards && rows.length" class="fluid-grid gap-3 [--min:8.4rem] sm:gap-4 sm:[--min:15rem]"><GearCard v-for="x in rows" :key="x.id" :item="x" /></div>
    <div v-else-if="rows.length" class="fluid-grid gap-3 [--min:24rem]"><ItemRow v-for="x in rows" :key="x.id" :item="x" :tick="list.tick" :picture="route.page === 'licences'" class="border-border bg-card" /></div>
    <Card v-else>
      <EmptyState :art="list.art" :title="list.rows().length ? 'Nothing matches' : `No ${list.title === 'SSH keys' ? 'keys' : list.title.toLowerCase()} yet`" :text="list.rows().length ? 'Try another filter or search.' : list.empty" />
    </Card>
  </div>
</template>
