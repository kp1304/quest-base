<script setup lang="ts">
// What needs you comes first, then every server and computer with the apps on it. One kind of service can be picked.
import { BellOff, Monitor, Plus, RefreshCw, Unplug } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import ItemRow from '@/components/ItemRow.vue'
import NeedRow from '@/components/NeedRow.vue'
import OtherSide from '@/components/OtherSide.vue'
import PageHeader from '@/components/PageHeader.vue'
import type { Choice } from '@/components/RowMenu.vue'
import RowMenu from '@/components/RowMenu.vue'
import Section from '@/components/Section.vue'
import ServerCard from '@/components/ServerCard.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Row } from '@/lib/model'
import { GROUPS, groupOf, purposeOf } from '@/lib/purpose'
import { newItem, route, setFilter } from '@/lib/route'
import { needy, setOff, stopped } from '@/lib/servers'
import type { Helper } from '@/lib/store'
import {
  app,
  fail,
  gear as machines,
  HELPER_VERSION,
  hostHere,
  isHere,
  nameOf,
  rescan,
  say,
  scans,
  services as running,
  sync,
} from '@/lib/store'
import { confirm, openDialog } from '@/lib/ui'

const gear = computed(() => machines.value.filter(isHere))
const services = computed(() => running.value.filter(isHere))
const search = ref('')
const order = Object.keys(GROUPS)
const words = (x: Row) =>
  [x.name, x.note, x.url, x.ports, x.image, purposeOf(x), GROUPS[groupOf(x)].name, nameOf(x.asset)]
    .join(' ')
    .toLowerCase()
const term = computed(() => search.value.trim().toLowerCase())
// The kinds you have, so there is never a button that leads to nothing.
const kinds = computed((): [string, string][] => {
  const have = order.filter(g => services.value.some(s => groupOf(s) === g && s.state !== 'gone'))
  return have.length > 1 ? [['all', 'All'], ...have.map((g): [string, string] => [g, GROUPS[g].name])] : []
})
const kind = computed({
  get: () => (kinds.value.some(k => k[0] === route.filter) ? route.filter : 'all'),
  set: setFilter,
})
const narrow = computed(() => !!term.value || kind.value !== 'all')
const shown = computed(() =>
  services.value.filter(
    x =>
      (term.value || x.state !== 'gone') &&
      (!term.value || words(x).includes(term.value)) &&
      (kind.value === 'all' || groupOf(x) === kind.value),
  ),
)
const elsewhere = computed(() =>
  term.value ? running.value.filter(x => !isHere(x) && words(x).includes(term.value)).length : 0,
)

const helperOf = (g: Row) => app.helpers.find(h => h.host === g.host)
const cards = computed(() => {
  const list = gear.value
    .filter(g => shown.value.some(s => s.asset === g.id) || (!narrow.value && (g.kind === 'server' || !!helperOf(g))))
    .sort((a, b) => a.name.localeCompare(b.name))
    .map(g => ({
      id: g.id,
      name: g.name,
      gear: g as Row | undefined,
      helper: helperOf(g),
      list: shown.value.filter(s => s.asset === g.id),
    }))
  const loose = shown.value.filter(s => !nameOf(s.asset))
  return loose.length
    ? [...list, { id: 'loose', name: 'Not linked to a computer', gear: undefined, helper: undefined, list: loose }]
    : list
})
// Servers are on all the time and come first. Your own computers only run a few things on the side.
const shelves = computed(() =>
  [
    { name: 'Servers', cards: cards.value.filter(c => c.gear?.kind === 'server') },
    { name: 'Computers', cards: cards.value.filter(c => c.gear && c.gear.kind !== 'server') },
    { name: 'Other services', cards: cards.value.filter(c => !c.gear) },
  ].filter(x => x.cards.length),
)

/* what needs you, on this side */
const asks = computed(() => needy.value.filter(isHere))
const down = computed(() => stopped.value.filter(isHere))

const disconnect = async (h: Helper) => {
  if (
    await confirm({
      title: `Disconnect ${h.host}?`,
      text: 'Its key stops working at once. Its gear and services stay here.',
      yes: 'Disconnect',
      danger: true,
    })
  )
    api({ op: 'disconnect', host: h.host })
      .then(() => {
        say(`${h.host} can no longer connect.`)
        return sync()
      })
      .catch(fail)
}
const menu = (h: Helper): Choice[] => [
  { name: 'Look again now', icon: RefreshCw, run: () => rescan(h.host) },
  ...(h.version < HELPER_VERSION
    ? [{ name: 'Update the helper', icon: Monitor, run: () => openDialog('computer') }]
    : []),
  { name: 'Disconnect', icon: Unplug, run: () => disconnect(h), danger: true },
]
const strays = computed(() => app.helpers.filter(h => hostHere(h.host) && !machines.value.some(g => g.host === h.host)))
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Servers">
      <Button v-if="app.mode === 'server'" variant="secondary" @click="openDialog('computer')"
        ><Monitor />Connect a computer</Button
      >
      <Button @click="newItem('service')"><Plus />Add service</Button>
    </PageHeader>

    <Section v-if="scans.length" title="New computers" description="They are not linked to any gear yet.">
      <Item v-for="s in scans" :key="s.id" size="sm" class="px-2"
        ><ItemContent
          ><ItemTitle class="text-base">{{ s.data.host }}</ItemTitle></ItemContent
        ><ItemActions><Button size="sm" @click="openDialog('scan', s.id)">Choose gear</Button></ItemActions></Item
      >
    </Section>

    <Section v-if="asks.length || down.length" title="Needs you" class="border-2 border-warning">
      <div class="divided">
        <NeedRow v-for="g in asks" :key="g.id" :item="g" picture
          ><Button
            v-if="helperOf(g)?.online"
            size="icon"
            variant="ghost"
            :aria-label="`Look at ${g.name} again`"
            title="Look again now"
            @click="rescan(g.host)"
            ><RefreshCw /></Button
        ></NeedRow>
        <ItemRow v-for="s in down" :key="s.id" :item="s" picture place
          ><StatusBadge :item="s" /><Button
            size="icon"
            variant="ghost"
            class="relative z-1"
            :aria-label="`${s.name} is off on purpose`"
            title="Off on purpose"
            @click="setOff(s, true)"
            ><BellOff /></Button
        ></ItemRow>
      </div>
    </Section>

    <FilterBar v-if="services.length" v-model:filter="kind" v-model:search="search" :options="kinds" />

    <template v-if="shelves.length">
      <section v-for="x in shelves" :key="x.name" class="grid gap-3" :aria-label="x.name">
        <h2 v-if="shelves.length > 1" class="text-lg font-bold">{{ x.name }}</h2>
        <div class="fluid-grid items-start gap-5 [--min:min(22rem,100%)]">
          <ServerCard
            v-for="c in x.cards"
            :key="c.id"
            :name="c.name"
            :gear="c.gear"
            :helper="c.helper"
            :services="c.list"
            :choices="c.helper && menu(c.helper)"
            :all="narrow"
          />
        </div>
      </section>
    </template>
    <EmptyState
      v-else-if="!elsewhere"
      art="server"
      :title="services.length ? 'Nothing matches' : 'No services yet'"
      :text="
        services.length
          ? 'Try another filter or search.'
          : 'Connect a computer and its services appear here by themselves.'
      "
    />

    <OtherSide :count="elsewhere" />
    <Section
      v-if="strays.length"
      title="Connected, but not in your gear"
      description="Its first look has not arrived yet, or its gear was deleted."
    >
      <div class="divided">
        <Item v-for="h in strays" :key="h.host" size="sm" class="px-2"
          ><ItemContent
            ><ItemTitle class="flex-wrap text-base"
              >{{ h.host
              }}<Badge :variant="h.online ? 'success' : 'destructive'">{{
                h.online ? 'Online' : 'Offline'
              }}</Badge></ItemTitle
            ></ItemContent
          ><ItemActions><RowMenu :label="`More for ${h.host}`" :choices="menu(h)" /></ItemActions
        ></Item>
      </div>
    </Section>
  </div>
</template>
