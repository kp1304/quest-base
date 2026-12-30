<script setup lang="ts">
// Quests, gear, reminders and keys share this page. Only the settings below differ.
import { Plus, Smartphone } from '@lucide/vue'
import { computed, ref, watch } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import GearCard from '@/components/GearCard.vue'
import ItemRow from '@/components/ItemRow.vue'
import PageHeader from '@/components/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import type { Row } from '@/lib/model'
import { cap, isDone, KINDS, LINES } from '@/lib/model'
import { isPhone, myPhone } from '@/lib/phone'
import { newItem, route, setFilter } from '@/lib/route'
import { app, gear, keys, nameOf, quests, upkeep } from '@/lib/store'
import { openDialog } from '@/lib/ui'

interface List { title: string, type: string, add: string, art: string, empty: string, rows: () => Row[], filters: () => [string, string][], match: (x: Row, f: string) => boolean, tick?: boolean, cards?: boolean }
const LISTS: Record<string, List> = {
  quests: { title: 'Quests', type: 'quest', add: 'Add quest', art: 'boss', empty: 'Pick the one big thing that matters most, and give it a few steps.', tick: true, rows: () => quests.value, filters: () => [['all', 'Open'], ...Object.keys(LINES).map((k): [string, string] => [k, cap(k)]), ['done', 'Completed']], match: (x, f) => f === 'done' ? isDone(x) : !isDone(x) && (f === 'all' || x.line === f) || (f === 'daily' && x.line === 'daily') },
  gear: { title: 'Gear', type: 'asset', add: 'Add gear', art: 'desktop', empty: 'Add what you own, or connect a computer and let it fill itself in.', cards: true, rows: () => gear.value, filters: () => [['all', 'All'], ...KINDS.filter(k => gear.value.some(g => g.kind === k)).map((k): [string, string] => [k, k === 'license' ? 'Licence' : cap(k)])], match: (x, f) => f === 'all' || x.kind === f },
  upkeep: { title: 'Upkeep', type: 'upkeep', add: 'Add reminder', art: 'cron', empty: 'Add renewals, warranties and maintenance, and see them here in time.', tick: true, rows: () => upkeep.value, filters: () => [['all', 'All'], ['renewal', 'Renewal'], ['maintenance', 'Maintenance'], ['ask', 'No date']], match: (x, f) => f === 'all' || (f === 'ask' ? !x.due : x.kind === f) },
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
const add = () => newItem(list.value.type, route.page === 'quests' && LINES[filter.value] ? { line: filter.value } : route.page === 'gear' && KINDS.includes(filter.value) ? { kind: filter.value } : {})
</script>

<template>
  <div class="grid gap-5">
    <PageHeader :title="list.title">
      <Button v-if="route.page === 'gear' && isPhone()" variant="secondary" @click="openDialog('phone')"><Smartphone />{{ app.items[myPhone()] ? 'Update this phone' : 'Add this phone' }}</Button>
      <Button @click="add"><Plus />{{ list.add }}</Button>
    </PageHeader>
    <FilterBar v-if="list.rows().length" v-model:filter="filter" v-model:search="search" :options="list.filters()" />
    <div v-if="list.cards && rows.length" class="grid grid-cols-[repeat(auto-fill,minmax(min(100%,15rem),1fr))] gap-4"><GearCard v-for="x in rows" :key="x.id" :item="x" /></div>
    <Card v-else class="gap-0 divided px-3 py-2">
      <ItemRow v-for="x in rows" :key="x.id" :item="x" :tick="list.tick" />
      <EmptyState v-if="!rows.length" :art="list.art" :title="list.rows().length ? 'Nothing matches' : `No ${list.title === 'SSH keys' ? 'keys' : list.title.toLowerCase()} yet`" :text="list.rows().length ? 'Try another filter or search.' : list.empty" />
    </Card>
  </div>
</template>
