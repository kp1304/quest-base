<script setup lang="ts">
// What needs looking after: computers with updates or a full disk, and everything with a date, such as licences,
// domains, rented servers, maintenance, warranties and SSH keys.
import { BellOff, Plus, RefreshCw } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import ItemRow from '@/components/ItemRow.vue'
import KeyReminder from '@/components/KeyReminder.vue'
import NeedRow from '@/components/NeedRow.vue'
import OtherSide from '@/components/OtherSide.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import SickRow from '@/components/SickRow.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import type { Row } from '@/lib/model'
import { dateOf, days, isTermed, stateOf } from '@/lib/model'
import { newItem, route, setFilter } from '@/lib/route'
import { diskHidden, hideDisk, machineCare, needs, needy } from '@/lib/servers'
import { app, coming, dated as every, isHere, movable, moveRenewals, nameOf, rescan } from '@/lib/store'

const dated = computed(() => every.value.filter(isHere))
const kind = (x: Row) =>
  x.t === 'asset' ? (['license', 'domain'].includes(x.kind) ? x.kind : 'rented') : x.t === 'key' ? 'key' : 'todo'
const KINDS: [string, string][] = [
  ['todo', 'Reminders'],
  ['license', 'Licences'],
  ['domain', 'Domains'],
  ['rented', 'Rented'],
  ['key', 'SSH keys'],
]
const HAS = (x: Row, s: string) => [x.name, x.note, x.where, nameOf(x.asset)].join(' ').toLowerCase().includes(s)
const caring = computed(() => machineCare.value.filter(isHere))
const options = computed((): [string, string][] => [
  ['all', 'All'],
  ...(caring.value.length || app.sick.length ? [['computer', 'Computers'] as [string, string]] : []),
  ...KINDS.filter(k => dated.value.some(x => kind(x) === k[0])),
])
const filter = computed({
  get: () => (options.value.some(o => o[0] === route.filter) ? route.filter : 'all'),
  set: setFilter,
})
const search = ref('')
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  return dated.value.filter(x => (filter.value === 'all' || kind(x) === filter.value) && (!s || HAS(x, s)))
})
// Computers and disks have no date. They are here for as long as something waits on them.
const care = computed(() => {
  const s = search.value.trim().toLowerCase()
  const on = ['all', 'computer'].includes(filter.value)
  const fits = (text: string) => on && (!s || text.toLowerCase().includes(s))
  return {
    machines: caring.value.filter(g => fits([g.name, ...needs(g, true)].join(' '))),
    drives: app.sick.filter(d => fits(`${d.name} disk`)),
  }
})
// Base shows both sides, so what waits on the other one is pointed to here. While searching it counts what matches.
const elsewhere = computed(() => {
  const s = search.value.trim().toLowerCase()
  const away = (l: Row[]) => l.filter(x => !isHere(x))
  return s
    ? away(every.value).filter(x => HAS(x, s)).length +
        away(machineCare.value).filter(g => [g.name, ...needs(g, true)].join(' ').toLowerCase().includes(s)).length
    : away([...coming.value, ...needy.value]).length
})
const over = (x: Row) =>
  isTermed(x) && (x.term === 'perpetual' || (x.term === 'ends' && !!dateOf(x) && days(dateOf(x)) < -30))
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
  [
    'What runs out',
    'Not tasks, so there is nothing to tick. When one needs you, it gets a button.',
    x => x.t !== 'upkeep',
  ],
]
const parts = computed(() =>
  PARTS.map(([title, text, is]) => {
    const mine = rows.value.filter(is)
    return {
      title,
      text,
      groups: GROUPS.map(([name, hint, fits]) => ({ name, hint, rows: mine.filter(fits) })).filter(g => g.rows.length),
    }
  }).filter(p => p.groups.length),
)
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Upkeep" description="What you have, and when it needs you.">
      <Button variant="secondary" @click="newItem('asset', { kind: 'license' })"><Plus />Add licence</Button>
      <Button variant="secondary" @click="newItem('asset', { kind: 'domain' })"><Plus />Add domain</Button>
      <Button @click="newItem('upkeep')"><Plus />Add reminder</Button>
    </PageHeader>
    <Item v-if="movable.length" variant="outline" class="bg-card">
      <ItemContent
        ><ItemTitle class="text-base"
          >{{ movable.length }}
          {{ movable.length > 1 ? 'renewals are still reminders' : 'renewal is still a reminder' }}</ItemTitle
        ><ItemDescription class="line-clamp-none"
          >Move the date onto the domain, licence or server itself, so it is no longer a task. You can undo
          it.</ItemDescription
        ></ItemContent
      >
      <ItemActions
        ><Button variant="secondary" @click="moveRenewals"
          >Move {{ movable.length > 1 ? 'them' : 'it' }}</Button
        ></ItemActions
      >
    </Item>
    <KeyReminder />
    <FilterBar
      v-if="dated.length || caring.length || app.sick.length"
      v-model:filter="filter"
      v-model:search="search"
      :options="options"
    />
    <OtherSide :count="elsewhere" />
    <div class="@container">
      <div
        class="grid items-start gap-5"
        :class="parts.length + (care.machines.length || care.drives.length ? 1 : 0) > 1 && '@4xl:grid-cols-2'"
      >
        <Section
          v-if="care.machines.length || care.drives.length"
          title="Computers"
          description="Updates, a restart or a full disk. Press one to see which updates, and how to install them. It goes away here after the next look."
        >
          <div class="divided">
            <SickRow v-for="d in care.drives" :key="d.id" :drive="d" />
            <NeedRow v-for="g in care.machines" :key="g.id" :item="g" picture all
              ><Button
                v-if="diskHidden(g)"
                size="sm"
                variant="ghost"
                :aria-label="`Show the disk warning of ${g.name} on Base again`"
                title="Hidden from Base. Press to show it there again"
                @click="hideDisk(g, false)"
                ><BellOff />Hidden on Base</Button
              ><Button
                v-if="app.helpers.find(h => h.host === g.host)?.online"
                size="icon"
                variant="ghost"
                :aria-label="`Look at ${g.name} again`"
                title="Look again now"
                @click="rescan(g.host)"
                ><RefreshCw /></Button
            ></NeedRow>
          </div>
        </Section>
        <Section v-for="p in parts" :key="p.title" :title="p.title" :description="p.text">
          <div v-for="g in p.groups" :key="g.name" class="not-first:mt-5">
            <h3 class="px-2 font-bold">{{ g.name }}</h3>
            <p v-if="g.hint" class="px-2 text-sm text-muted-foreground">{{ g.hint }}</p>
            <div class="divided"><ItemRow v-for="x in g.rows" :key="x.id" :item="x" tick picture /></div>
          </div>
        </Section>
      </div>
    </div>
    <Card v-if="!parts.length && !care.machines.length && !care.drives.length && !elsewhere"
      ><EmptyState
        art="cron"
        :title="dated.length || caring.length ? 'Nothing matches' : 'Nothing to keep up yet'"
        :text="
          dated.length || caring.length
            ? 'Try another filter or search.'
            : 'Add licences, domains, warranties and maintenance, and see them here in time.'
        "
    /></Card>
  </div>
</template>
