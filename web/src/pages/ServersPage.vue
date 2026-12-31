<script setup lang="ts">
// Every computer with what runs on it. What needs you comes first, and one kind of service can be picked.
import { BellOff, ExternalLink, Monitor, Plus, RefreshCw, ShieldAlert, Unplug } from '@lucide/vue'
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
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Row } from '@/lib/model'
import { clock } from '@/lib/model'
import { GROUPS, groupOf, purposeOf } from '@/lib/purpose'
import { newItem, openItem, route, setFilter } from '@/lib/route'
import { hasUpdate, needy, setOff, stopped, updateParts } from '@/lib/servers'
import type { Helper } from '@/lib/store'
import { app, fail, gear as machines, HELPER_VERSION, hostHere, isHere, nameOf, say, scans, services as running, sync } from '@/lib/store'
import { confirm, openDialog } from '@/lib/ui'

const gear = computed(() => machines.value.filter(isHere)), services = computed(() => running.value.filter(isHere))
const search = ref(''), order = Object.keys(GROUPS)
const words = (x: Row) => [x.name, x.note, x.url, x.ports, x.image, purposeOf(x), GROUPS[groupOf(x)].name, nameOf(x.asset)].join(' ').toLowerCase()
const term = computed(() => search.value.trim().toLowerCase())
// The kinds you have, so there is never a button that leads to nothing.
const kinds = computed((): [string, string][] => { const have = order.filter(g => services.value.some(s => groupOf(s) === g && s.state !== 'gone')); return have.length > 1 ? [['all', 'All'], ...have.map((g): [string, string] => [g, GROUPS[g].name])] : [] })
const kind = computed({ get: () => kinds.value.some(k => k[0] === route.filter) ? route.filter : 'all', set: setFilter })
const narrow = computed(() => !!term.value || kind.value !== 'all')
const shown = computed(() => services.value.filter(x => (term.value || x.state !== 'gone') && (!term.value || words(x).includes(term.value)) && (kind.value === 'all' || groupOf(x) === kind.value)))
const elsewhere = computed(() => term.value ? running.value.filter(x => !isHere(x) && words(x).includes(term.value)).length : 0)

const helperOf = (g: Row) => app.helpers.find(h => h.host === g.host)
const groups = (l: Row[]) => order.map(g => ({ key: g, name: GROUPS[g].name, list: l.filter(s => groupOf(s) === g) })).filter(x => x.list.length)
const cards = computed(() => {
  const list = gear.value.filter(g => shown.value.some(s => s.asset === g.id) || (!narrow.value && (g.kind === 'server' || !!helperOf(g)))).sort((a, b) => +(b.kind === 'server') - +(a.kind === 'server') || a.name.localeCompare(b.name)).map(g => ({ id: g.id, name: g.name, gear: g as Row | undefined, helper: helperOf(g), groups: groups(shown.value.filter(s => s.asset === g.id)) }))
  const loose = shown.value.filter(s => !nameOf(s.asset))
  return loose.length ? [...list, { id: 'loose', name: 'Not linked to a computer', gear: undefined, helper: undefined, groups: groups(loose) }] : list
})
const about = (c: { gear?: Row, helper?: Helper }) => {
  const h = c.helper, g = c.gear
  return !g ? 'Open one and choose what it runs on.' : [g.addr, h?.models.length && `${h.models.length} AI model${h.models.length > 1 ? 's' : ''}`, h && !h.online ? (h.seen ? 'last seen ' + clock(h.seen) : 'never seen') : g.scanned ? 'looked at ' + g.scanned : 'not looked at yet'].filter(Boolean).join(', ')
}

/* what needs you, on this side */
const asks = computed(() => needy.value.filter(isHere)), down = computed(() => stopped.value.filter(isHere))
const silent = computed(() => gear.value.filter(g => g.kind === 'server' && helperOf(g)?.online === false))
// The machines' own background work is only worth a look when something is wrong with it.
const open = ref<string[]>([])
const quiet = (id: string, key: string) => key === 'system' && !narrow.value && !open.value.includes(id)
const seen = (id: string, g: { key: string, list: Row[] }) => quiet(id, g.key) ? g.list.filter(s => s.state !== 'running') : g.list
const flip = (id: string) => { open.value = open.value.includes(id) ? open.value.filter(x => x !== id) : [...open.value, id] }
const unknown = computed(() => services.value.filter(s => !purposeOf(s) && s.state !== 'gone').length)

const rescan = (host: string) => api({ op: 'scan', host }).then(() => say(`Asked ${host} to look again. It takes a minute.`), fail)
const disconnect = async (h: Helper) => {
  if (await confirm({ title: `Disconnect ${h.host}?`, text: 'Its key stops working at once. Its gear and services stay here.', yes: 'Disconnect', danger: true }))
    api({ op: 'disconnect', host: h.host }).then(() => { say(`${h.host} can no longer connect.`); return sync() }).catch(fail)
}
const menu = (h: Helper): Choice[] => [
  { name: 'Look again now', icon: RefreshCw, run: () => rescan(h.host) },
  ...(h.version < HELPER_VERSION ? [{ name: 'Update the helper', icon: Monitor, run: () => openDialog('computer') }] : []),
  { name: 'Disconnect', icon: Unplug, run: () => disconnect(h), danger: true },
]
const strays = computed(() => app.helpers.filter(h => hostHere(h.host) && !machines.value.some(g => g.host === h.host)))
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Servers">
      <Button v-if="app.mode === 'server'" variant="secondary" @click="openDialog('computer')"><Monitor />Connect a computer</Button>
      <Button @click="newItem('service')"><Plus />Add service</Button>
    </PageHeader>

    <Section v-if="scans.length" title="New computers" description="They are not linked to any gear yet.">
      <Item v-for="s in scans" :key="s.id" size="sm" class="px-2"><ItemContent><ItemTitle class="text-base">{{ s.data.host }}</ItemTitle></ItemContent><ItemActions><Button size="sm" @click="openDialog('scan', s.id)">Choose gear</Button></ItemActions></Item>
    </Section>

    <Section v-if="asks.length || down.length || silent.length" title="Needs you" class="border-2 border-warning">
      <div class="divided">
        <NeedRow v-for="g in asks" :key="g.id" :item="g" picture><Button v-if="helperOf(g)?.online" size="icon" variant="ghost" :aria-label="`Look at ${g.name} again`" title="Look again now" @click="rescan(g.host)"><RefreshCw /></Button></NeedRow>
        <ItemRow v-for="g in silent" :key="`off-${g.id}`" :item="g" picture><Badge variant="destructive">Offline</Badge></ItemRow>
        <ItemRow v-for="s in down" :key="s.id" :item="s" picture place><StatusBadge :item="s" /><Button size="icon" variant="ghost" class="relative z-1" :aria-label="`${s.name} is off on purpose`" title="Off on purpose" @click="setOff(s, true)"><BellOff /></Button></ItemRow>
      </div>
    </Section>

    <FilterBar v-if="services.length" v-model:filter="kind" v-model:search="search" :options="kinds" />
    <p v-if="unknown && !narrow" class="text-muted-foreground">{{ unknown }} {{ unknown === 1 ? 'service has' : 'services have' }} no purpose written yet. Open one and fill in <b>What it is for</b>, and it stays that way after every scan.</p>

    <div v-if="cards.length" class="fluid-grid items-start gap-5 [--min:min(22rem,100%)]">
      <Section v-for="c in cards" :key="c.id" :title="c.name" :description="about(c)">
        <template v-if="c.gear" #action><div class="flex items-center"><Button variant="ghost" size="sm" :aria-label="`Open ${c.name}`" @click="openItem(c.id)">Open</Button><RowMenu v-if="c.helper" :label="`More for ${c.name}`" :choices="menu(c.helper)" /></div></template>
        <div v-if="c.helper || c.gear?.updates" class="mb-2 flex flex-wrap gap-2 px-2">
          <Badge v-if="c.helper" :variant="c.helper.online ? 'success' : 'destructive'">{{ c.helper.online ? 'Online' : 'Offline' }}</Badge>
          <Badge v-for="(x, i) in updateParts(c.gear)" :key="i" :variant="x.calm ? 'secondary' : 'warning'"><ShieldAlert v-if="x.safety" />{{ x.text }}</Badge>
          <Badge v-if="c.gear?.updates && !c.gear.updates.all && !c.gear.updates.reboot" variant="secondary">Up to date</Badge>
          <Badge v-if="c.helper && c.helper.version < HELPER_VERSION" variant="warning">Helper is outdated</Badge>
        </div>
        <div v-for="g in c.groups" :key="g.key" class="mt-3 first-of-type:mt-0">
          <div class="flex min-h-9 items-center justify-between gap-2 px-2"><h3 class="text-sm font-bold text-muted-foreground">{{ g.name }}</h3>
            <Button v-if="g.key === 'system' && !narrow && g.list.some(s => s.state === 'running')" variant="ghost" size="sm" :aria-expanded="open.includes(c.id)" @click="flip(c.id)">{{ open.includes(c.id) ? 'Hide' : `${g.list.filter(s => s.state === 'running').length} running fine` }}</Button>
          </div>
          <div class="divided"><ItemRow v-for="s in seen(c.id, g)" :key="s.id" :item="s" picture>
            <div class="grid justify-items-end gap-1"><StatusBadge :item="s" /><Badge v-if="hasUpdate(s, c.gear)" variant="warning">Update waiting</Badge></div>
            <Button v-if="s.url" as="a" :href="s.url" target="_blank" rel="noopener noreferrer" size="icon" variant="ghost" class="relative z-1" :aria-label="`Go to ${s.name}`" title="Go to it"><ExternalLink /></Button>
          </ItemRow></div>
        </div>
        <p v-if="!c.groups.length" class="px-2 py-3 text-muted-foreground">No services recorded.</p>
      </Section>
    </div>
    <EmptyState v-else-if="!elsewhere" art="server" :title="services.length ? 'Nothing matches' : 'No services yet'" :text="services.length ? 'Try another filter or search.' : 'Connect a computer and its services appear here by themselves.'" />

    <OtherSide :count="elsewhere" />
    <Section v-if="strays.length" title="Connected, but not in your gear" description="Its first look has not arrived yet, or its gear was deleted.">
      <div class="divided"><Item v-for="h in strays" :key="h.host" size="sm" class="px-2"><ItemContent><ItemTitle class="flex-wrap text-base">{{ h.host }}<Badge :variant="h.online ? 'success' : 'destructive'">{{ h.online ? 'Online' : 'Offline' }}</Badge></ItemTitle></ItemContent><ItemActions><RowMenu :label="`More for ${h.host}`" :choices="menu(h)" /></ItemActions></Item></div>
    </Section>
  </div>
</template>
