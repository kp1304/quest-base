<script setup lang="ts">
// Quests, gear and keys share this page. Only the settings below differ.
import { Link, Plus, RefreshCw, Smartphone } from '@lucide/vue'
import { computed, ref, watch } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import GearCard from '@/components/GearCard.vue'
import KeyReminder from '@/components/KeyReminder.vue'
import ItemRow from '@/components/ItemRow.vue'
import OtherSide from '@/components/OtherSide.vue'
import PasswordFile from '@/components/PasswordFile.vue'
import PageHeader from '@/components/PageHeader.vue'
import SshMap from '@/components/ssh/SshMap.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import type { Row } from '@/lib/model'
import { AREAS, cap, isDone, KINDS, LINES } from '@/lib/model'
import { isPhone, myPhone } from '@/lib/phone'
import { area, newItem, route, setFilter } from '@/lib/route'
import { app, gear, isHere, keys, nameOf, quests } from '@/lib/store'
import { openDialog } from '@/lib/ui'

interface List {
  title: string
  type: string
  add: string
  art: string
  empty: string
  rows: () => Row[]
  filters: () => [string, string][]
  match: (x: Row, f: string) => boolean
  tick?: boolean
  cards?: boolean
}
const things = computed(() => gear.value.filter(g => isHere(g) && !['domain', 'license'].includes(g.kind)))
const LISTS: Record<string, List> = {
  quests: {
    title: 'Quests',
    type: 'quest',
    add: 'Add quest',
    art: 'quest',
    empty: 'Pick the one big thing you want to finish, and give it a few steps.',
    tick: true,
    rows: () => quests.value.filter(isHere),
    filters: () => [
      ['all', 'Open'],
      ...Object.keys(LINES).map((k): [string, string] => [k, cap(k)]),
      ['done', 'Completed'],
    ],
    match: (x, f) =>
      f === 'done' ? isDone(x) : (!isDone(x) && (f === 'all' || x.line === f)) || (f === 'daily' && x.line === 'daily'),
  },
  gear: {
    title: 'Gear',
    type: 'asset',
    add: 'Add gear',
    art: 'desktop',
    empty: 'Add what you own, or connect a computer and let it fill itself in.',
    cards: true,
    rows: () => things.value,
    filters: () => [
      ['all', 'All'],
      ...KINDS.filter(k => things.value.some(g => g.kind === k)).map((k): [string, string] => [k, cap(k)]),
    ],
    match: (x, f) => f === 'all' || x.kind === f,
  },
  keys: {
    title: 'SSH keys',
    type: 'key',
    add: 'Add key',
    art: 'license',
    empty: 'Add the one line inside a .pub file, or connect a computer to collect them all.',
    rows: () => keys.value.filter(isHere),
    filters: () => [],
    match: () => true,
  },
}
const list = computed(() => LISTS[route.page] || LISTS.quests)
const search = ref('')
watch(
  () => route.page,
  () => (search.value = ''),
)
const filter = computed({
  get: () => (list.value.filters().some(f => f[0] === route.filter) ? route.filter : 'all'),
  set: setFilter,
})
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  return list.value
    .rows()
    .filter(
      x =>
        list.value.match(x, filter.value) &&
        (!s ||
          [x.name, x.note, x.where, x.host, x.pub, ...Object.values(x.spec || {}), nameOf(x.asset)]
            .join(' ')
            .toLowerCase()
            .includes(s)),
    )
})
/* what the same search would find on the other side */
const matches = (x: Row) => {
  const s = search.value.trim().toLowerCase()
  return !!s && [x.name, x.note, x.where, x.host].join(' ').toLowerCase().includes(s)
}
const elsewhere = computed(
  () =>
    (route.page === 'keys'
      ? keys.value
      : route.page === 'gear'
        ? gear.value.filter(g => !['domain', 'license'].includes(g.kind))
        : quests.value
    ).filter(x => !isHere(x) && matches(x)).length,
)
const add = () =>
  newItem(
    list.value.type,
    route.page === 'quests' && LINES[filter.value]
      ? { line: filter.value }
      : route.page === 'gear' && KINDS.includes(filter.value)
        ? { kind: filter.value }
        : {},
  )
</script>

<template>
  <div class="grid gap-5">
    <PageHeader :title="list.title">
      <Button v-if="route.page === 'gear' && isPhone()" variant="secondary" @click="openDialog('phone')"
        ><Smartphone />{{ app.items[myPhone()] ? 'Update this phone' : 'Add this phone' }}</Button
      >
      <Button v-if="route.page === 'keys'" variant="secondary" @click="openDialog('ssh')"
        ><Link />Connect devices</Button
      >
      <Button v-if="route.page === 'keys' && app.mode === 'server'" variant="secondary" @click="openDialog('renew')"
        ><RefreshCw />Renew a key</Button
      >
      <Button @click="add"><Plus />{{ list.add }}</Button>
    </PageHeader>
    <KeyReminder v-if="route.page === 'keys'" />
    <SshMap v-if="route.page === 'keys'" />
    <FilterBar v-if="list.rows().length" v-model:filter="filter" v-model:search="search" :options="list.filters()" />
    <div v-if="list.cards && rows.length" class="fluid-grid gap-3 [--min:8.4rem] sm:gap-4 sm:[--min:15rem]">
      <GearCard v-for="x in rows" :key="x.id" :item="x" />
    </div>
    <div v-else-if="rows.length" class="fluid-grid gap-3 [--min:24rem]">
      <ItemRow v-for="x in rows" :key="x.id" :item="x" :tick="list.tick" class="border-border bg-card" />
    </div>
    <Card v-else-if="!elsewhere">
      <EmptyState
        :art="list.art"
        :title="
          list.rows().length
            ? 'Nothing matches'
            : `No ${list.title === 'SSH keys' ? 'keys' : list.title.toLowerCase()} yet under ${AREAS[area]}`
        "
        :text="list.rows().length ? 'Try another filter or search.' : list.empty"
      />
    </Card>
    <OtherSide :count="elsewhere" />
    <PasswordFile v-if="route.page === 'keys' && app.mode === 'server'" :key="area" />
  </div>
</template>
