<script setup lang="ts">
// One server or computer: how it is doing, its disks, and the apps you use. Everything else is one press away.
import { ChevronDown, ExternalLink, ShieldAlert } from '@lucide/vue'
import { computed, ref } from 'vue'
import ItemRow from '@/components/ItemRow.vue'
import Meter from '@/components/Meter.vue'
import type { Choice } from '@/components/RowMenu.vue'
import RowMenu from '@/components/RowMenu.vue'
import Section from '@/components/Section.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { size } from '@/lib/hardware'
import type { Row } from '@/lib/model'
import { clock } from '@/lib/model'
import { GROUPS, groupOf, purposeOf } from '@/lib/purpose'
import { openItem } from '@/lib/route'
import { hasUpdate, isApp, isBroken, updateParts } from '@/lib/servers'
import type { Helper } from '@/lib/store'
import { HELPER_VERSION } from '@/lib/store'

// all: show every service it is given, for a search or one kind of service
const props = withDefaults(
  defineProps<{ name: string; gear?: Row; helper?: Helper; services: Row[]; choices?: Choice[]; all?: boolean }>(),
  { all: false },
)
const open = ref(false)
const about = computed(() => {
  const h = props.helper
  const g = props.gear
  return !g
    ? 'Open one and choose what it runs on.'
    : [
        g.addr,
        h?.models.length && `${h.models.length} AI model${h.models.length > 1 ? 's' : ''}`,
        h && !h.online
          ? h.seen
            ? 'last seen ' + clock(h.seen)
            : 'never seen'
          : g.scanned
            ? 'looked at ' + g.scanned
            : 'not looked at yet',
      ]
        .filter(Boolean)
        .join(', ')
})
// The fullest disks first. Small ones are for starting up, not for your files.
const disks = computed(() =>
  (props.gear?.hw?.vols || [])
    .filter((v: any) => v.gb >= 5)
    .map((v: any) => ({ ...v, used: (1 - v.free / v.gb) * 100 }))
    .sort((a: any, b: any) => b.used - a.used)
    .slice(0, 3),
)
const top = (s: Row) => props.all || !props.gear || isBroken(s) || isApp(s)
const first = computed(() => props.services.filter(top).sort((a, b) => +isBroken(b) - +isBroken(a)))
const rest = computed(() => props.services.filter(s => !top(s)))
const groups = computed(() =>
  Object.keys(GROUPS)
    .map(k => ({ key: k, name: GROUPS[k].name, list: rest.value.filter(s => groupOf(s) === k) }))
    .filter(g => g.list.length),
)
const unknown = computed(() => rest.value.filter(s => !purposeOf(s)).length)
</script>

<template>
  <Section :title="name" :description="about">
    <template v-if="gear" #action
      ><div class="flex items-center">
        <Button variant="ghost" size="sm" :aria-label="`Open ${name}`" @click="openItem(gear.id)">Open</Button
        ><RowMenu v-if="choices" :label="`More for ${name}`" :choices="choices" /></div
    ></template>
    <div v-if="helper || gear?.updates" class="mb-3 flex flex-wrap gap-2 px-2">
      <Badge
        v-if="helper"
        :variant="helper.online ? 'success' : gear?.kind === 'server' ? 'destructive' : 'secondary'"
        >{{ helper.online ? 'Online' : 'Offline' }}</Badge
      >
      <Badge v-for="(x, i) in updateParts(gear)" :key="i" :variant="x.calm ? 'secondary' : 'warning'"
        ><ShieldAlert v-if="x.safety" />{{ x.text }}</Badge
      >
      <Badge v-if="gear?.updates && !gear.updates.all && !gear.updates.reboot" variant="secondary">Up to date</Badge>
      <Badge v-if="helper && helper.version < HELPER_VERSION" variant="warning">Helper is outdated</Badge>
    </div>
    <div v-if="disks.length && !all" class="mb-3 grid gap-2 px-2 text-sm">
      <div v-for="d in disks" :key="d.name" class="grid gap-1">
        <div class="flex justify-between gap-3">
          <span class="wrap-anywhere">{{ d.name === '/' ? 'Main disk' : d.name }}</span><span
            class="shrink-0 text-muted-foreground"
            >{{ size(d.free) }} free of {{ size(d.gb) }}</span
          >
        </div>
        <Meter
          :value="d.used"
          :label="`${d.name === '/' ? 'Main disk' : d.name} used`"
          :tone="d.used >= 90 ? 'destructive' : 'shelf'"
        />
      </div>
    </div>
    <div v-if="first.length" class="divided">
      <ItemRow v-for="s in first" :key="s.id" :item="s" picture>
        <div class="grid justify-items-end gap-1">
          <StatusBadge :item="s" /><Badge v-if="hasUpdate(s, gear)" variant="warning">Update waiting</Badge>
        </div>
        <Button
          v-if="s.url"
          as="a"
          :href="s.url"
          target="_blank"
          rel="noopener noreferrer"
          size="icon"
          variant="ghost"
          class="relative z-1"
          :aria-label="`Go to ${s.name}`"
          title="Go to it"
          ><ExternalLink
        /></Button>
      </ItemRow>
    </div>
    <p v-else-if="!rest.length" class="px-2 py-3 text-muted-foreground">No services recorded.</p>
    <template v-if="rest.length">
      <Button variant="ghost" size="sm" class="mt-2" :aria-expanded="open" @click="open = !open"
        ><ChevronDown class="transition-transform" :class="open && 'rotate-180'" />{{
          open
            ? 'Hide the rest'
            : first.length
              ? `${rest.length} more in the background`
              : `${rest.length} in the background`
        }}</Button
      >
      <div v-if="open">
        <div v-for="g in groups" :key="g.key" class="mt-3">
          <h3 class="px-2 text-sm font-bold text-muted-foreground">{{ g.name }}</h3>
          <div class="divided">
            <ItemRow v-for="s in g.list" :key="s.id" :item="s" picture
              ><div class="grid justify-items-end gap-1">
                <StatusBadge :item="s" /><Badge v-if="hasUpdate(s, gear)" variant="warning">Update waiting</Badge>
              </div></ItemRow
            >
          </div>
        </div>
        <p v-if="unknown" class="mt-3 px-2 text-sm text-muted-foreground">
          Not sure what one does? Open it and fill in <b>What it is for</b>. It stays that way after every scan.
        </p>
      </div>
    </template>
  </Section>
</template>
