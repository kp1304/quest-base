<script setup lang="ts">
import { Monitor, Plus, RefreshCw, Unplug } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import ItemRow from '@/components/ItemRow.vue'
import OtherSide from '@/components/OtherSide.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Row } from '@/lib/model'
import { clock } from '@/lib/model'
import { GROUPS, groupOf, purposeOf } from '@/lib/purpose'
import { newItem, openItem, route, setFilter } from '@/lib/route'
import type { Helper } from '@/lib/store'
import { app, fail, gear as machines, HELPER_VERSION, hostHere, isHere, nameOf, say, scans, services as running, sync } from '@/lib/store'
import { confirm, openDialog } from '@/lib/ui'

const gear = computed(() => machines.value.filter(isHere)), services = computed(() => running.value.filter(isHere))
const search = ref(''), views: [string, string][] = [['purpose', 'By purpose'], ['machine', 'By computer']]
const view = computed({ get: () => route.filter === 'machine' ? 'machine' : 'purpose', set: setFilter })
const searching = computed(() => !!search.value.trim())
const shown = computed(() => { const s = search.value.trim().toLowerCase(); return services.value.filter(x => !s || [x.name, x.note, x.url, x.ports, x.image, purposeOf(x), GROUPS[groupOf(x)].name, nameOf(x.asset)].join(' ').toLowerCase().includes(s)) })
const elsewhere = computed(() => { const s = search.value.trim().toLowerCase(); return s ? running.value.filter(x => !isHere(x) && [x.name, x.note, x.url, x.ports, purposeOf(x), nameOf(x.asset)].join(' ').toLowerCase().includes(s)).length : 0 })
const order = Object.keys(GROUPS)
const sections = computed(() => {
  if (view.value === 'purpose') return order.map(g => ({ id: '', key: g, name: GROUPS[g].name, about: GROUPS[g].about, services: shown.value.filter(s => groupOf(s) === g && (searching.value || s.state !== 'gone')) })).filter(x => x.services.length)
  const sorted = [...shown.value].sort((a, b) => order.indexOf(groupOf(a)) - order.indexOf(groupOf(b)))
  const list = gear.value.filter(g => sorted.some(s => s.asset === g.id) || (!searching.value && g.kind === 'server')).map(g => ({ id: g.id, key: g.id, name: g.name, about: [g.addr, g.scanned ? 'scanned ' + g.scanned : 'not scanned yet'].filter(Boolean).join(', '), services: sorted.filter(s => s.asset === g.id) }))
  const loose = sorted.filter(s => !nameOf(s.asset))
  return loose.length ? [...list, { id: '', key: 'loose', name: 'Not linked to a machine', about: '', services: loose }] : list
})
// The machines' own background work is only worth a look when something is wrong with it.
const all = ref(false)
const quiet = (key: string, s: Row) => key === 'system' && !all.value && !searching.value && s.state === 'running'
const unknown = computed(() => services.value.filter(s => !purposeOf(s) && s.state !== 'gone').length)
const about = (h: Helper) => [h.models.length ? `${h.models.length} AI model${h.models.length > 1 ? 's' : ''}` : 'No AI models', !h.online && (h.seen ? 'last seen ' + clock(h.seen) : 'never seen')].filter(Boolean).join(', ')
const rescan = (h: Helper) => api({ op: 'scan', host: h.host }).then(() => say(`Asked ${h.host} for a new scan. It arrives here when ready.`), fail)
const disconnect = async (h: Helper) => {
  if (await confirm({ title: `Disconnect ${h.host}?`, text: 'Its key stops working at once. Its gear and services stay here.', yes: 'Disconnect', danger: true }))
    api({ op: 'disconnect', host: h.host }).then(() => { say(`${h.host} can no longer connect.`); return sync() }).catch(fail)
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Servers">
      <Button v-if="app.mode === 'server'" variant="secondary" @click="openDialog('computer')"><Monitor />Connect a computer</Button>
      <Button @click="newItem('service')"><Plus />Add service</Button>
    </PageHeader>

    <Section v-if="scans.length" title="New scans" description="These computers are not linked to any gear yet.">
      <Item v-for="s in scans" :key="s.id" size="sm" class="px-2"><ItemContent><ItemTitle class="text-base">{{ s.data.host }}</ItemTitle></ItemContent><ItemActions><Button size="sm" @click="openDialog('scan', s.id)">Choose gear</Button></ItemActions></Item>
    </Section>

    <FilterBar v-if="services.length" v-model:filter="view" v-model:search="search" :options="views" />
    <p v-if="unknown" class="text-muted-foreground">{{ unknown }} {{ unknown === 1 ? 'service has' : 'services have' }} no purpose written yet. Open one and fill in <b>What it is for</b>, and it stays that way after every scan.</p>
    <div v-if="sections.length" class="fluid-grid gap-5 [--min:22rem]">
      <Section v-for="m in sections" :key="m.key" :title="m.name" :description="m.about">
        <template v-if="m.id" #action><Button variant="ghost" size="sm" :aria-label="`Open ${m.name}`" @click="openItem(m.id)">Open</Button></template>
        <div v-if="m.services.length" class="divided"><ItemRow v-for="s in m.services.filter(s => !quiet(m.key, s))" :key="s.id" :item="s" :place="view === 'purpose'" picture /></div>
        <p v-else class="px-2 py-3 text-muted-foreground">No services recorded.</p>
        <Button v-if="m.key === 'system' && !searching && m.services.some(s => s.state === 'running')" variant="ghost" size="sm" class="mt-1" :aria-expanded="all" @click="all = !all">{{ all ? 'Show less' : `Show ${m.services.filter(s => s.state === 'running').length} running fine` }}</Button>
      </Section>
    </div>
    <EmptyState v-else-if="!elsewhere" art="server" :title="services.length ? 'Nothing matches' : 'No services yet'" :text="services.length ? 'Try another filter or search.' : 'Connect a computer and its services appear here by themselves.'" />

    <OtherSide :count="elsewhere" />
    <Section v-if="app.mode === 'server'" title="Connected computers" :description="app.helpers.length ? '' : 'None yet. A connected computer reports its specs and services every day, and can lend its AI models.'">
      <div class="fluid-grid gap-3 [--min:26rem]">
        <Item v-for="h in app.helpers.filter(h => hostHere(h.host))" :key="h.host" variant="outline" size="sm">
          <ItemContent>
            <ItemTitle class="flex-wrap text-base">{{ h.host }}<Badge :variant="h.online ? 'success' : 'destructive'">{{ h.online ? 'Online' : 'Offline' }}</Badge><Badge v-if="h.version < HELPER_VERSION" variant="warning">Helper is outdated</Badge></ItemTitle>
            <ItemDescription>{{ about(h) }}</ItemDescription>
          </ItemContent>
          <ItemActions class="flex-wrap">
            <Button v-if="h.version < HELPER_VERSION" size="sm" @click="openDialog('computer')">Update</Button>
            <Button size="sm" variant="secondary" @click="rescan(h)"><RefreshCw />Scan now</Button>
            <Button size="sm" variant="ghost" @click="disconnect(h)"><Unplug />Disconnect</Button>
          </ItemActions>
        </Item>
      </div>
    </Section>
  </div>
</template>
