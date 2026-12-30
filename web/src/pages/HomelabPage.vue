<script setup lang="ts">
import { Monitor, Plus, RefreshCw, Unplug } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import ItemRow from '@/components/ItemRow.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import { cap, clock, SERVICE_KINDS } from '@/lib/model'
import { newItem, openItem, route, setFilter } from '@/lib/route'
import type { Helper } from '@/lib/store'
import { app, fail, gear, HELPER_VERSION, nameOf, say, scans, services, sync } from '@/lib/store'
import { confirm, openDialog } from '@/lib/ui'

const search = ref(''), filters = computed((): [string, string][] => [['all', 'All'], ...SERVICE_KINDS.filter(k => services.value.some(s => s.kind === k)).map((k): [string, string] => [k, cap(k)])])
const filter = computed({ get: () => filters.value.some(f => f[0] === route.filter) ? route.filter : 'all', set: setFilter })
const shown = computed(() => { const s = search.value.trim().toLowerCase(); return services.value.filter(x => (filter.value === 'all' || x.kind === filter.value) && (!s || [x.name, x.note, x.url, nameOf(x.asset)].join(' ').toLowerCase().includes(s))) })
const machines = computed(() => {
  const plain = filter.value === 'all' && !search.value.trim()
  const list = gear.value.filter(g => shown.value.some(s => s.asset === g.id) || (plain && g.kind === 'server')).map(g => ({ id: g.id, name: g.name, about: g.scanned ? 'Scanned ' + g.scanned : 'Not scanned yet', services: shown.value.filter(s => s.asset === g.id) }))
  const loose = shown.value.filter(s => !nameOf(s.asset))
  return loose.length ? [...list, { id: '', name: 'Not linked to a machine', about: '', services: loose }] : list
})
const about = (h: Helper) => [h.models.length ? `${h.models.length} AI model${h.models.length > 1 ? 's' : ''}` : 'No AI models', !h.online && (h.seen ? 'last seen ' + clock(h.seen) : 'never seen')].filter(Boolean).join(', ')
const rescan = (h: Helper) => api({ op: 'scan', host: h.host }).then(() => say(`Asked ${h.host} for a new scan. It arrives here when ready.`), fail)
const disconnect = async (h: Helper) => {
  if (await confirm({ title: `Disconnect ${h.host}?`, text: 'Its key stops working at once. Its gear and services stay here.', yes: 'Disconnect', danger: true }))
    api({ op: 'disconnect', host: h.host }).then(() => { say(`${h.host} can no longer connect.`); return sync() }).catch(fail)
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Homelab">
      <Button v-if="app.mode === 'server'" variant="secondary" @click="openDialog('computer')"><Monitor />Connect a computer</Button>
      <Button @click="newItem('service')"><Plus />Add service</Button>
    </PageHeader>

    <Section v-if="scans.length" title="New scans" description="These computers are not linked to any gear yet.">
      <Item v-for="s in scans" :key="s.id" size="sm" class="px-2"><ItemContent><ItemTitle class="text-base">{{ s.data.host }}</ItemTitle></ItemContent><ItemActions><Button size="sm" @click="openDialog('scan', s.id)">Choose gear</Button></ItemActions></Item>
    </Section>

    <Section v-if="app.mode === 'server'" title="Connected computers" :description="app.helpers.length ? '' : 'None yet. A connected computer reports its specs and services every day, and can lend its AI models.'">
      <div class="fluid-grid gap-3 [--min:26rem]">
        <Item v-for="h in app.helpers" :key="h.host" variant="outline" size="sm">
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

    <FilterBar v-if="services.length" v-model:filter="filter" v-model:search="search" :options="filters" />
    <div v-if="machines.length" class="fluid-grid gap-5 [--min:20rem]">
      <Section v-for="m in machines" :key="m.id" :title="m.name" :description="m.about">
        <template v-if="m.id" #action><Button variant="ghost" size="sm" :aria-label="`Open ${m.name}`" @click="openItem(m.id)">Open</Button></template>
        <div v-if="m.services.length" class="divided"><ItemRow v-for="s in m.services" :key="s.id" :item="s" picture /></div>
        <p v-else class="px-2 py-3 text-muted-foreground">No services recorded.</p>
      </Section>
    </div>
    <EmptyState v-else art="server" :title="services.length ? 'Nothing matches' : 'No services yet'" :text="services.length ? 'Try another filter or search.' : 'Connect a computer and its services appear here by themselves.'" />
  </div>
</template>
