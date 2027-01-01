<script setup lang="ts">
// One drive on the page, under the computer it is in.
import { HeartPulse, Pencil } from '@lucide/vue'
import { computed } from 'vue'
import DriveIcon from '@/components/DriveIcon.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import type { Drive } from '@/lib/drives'
import {
  computerName,
  count,
  DRIVE_KINDS,
  fullName,
  HEALTH,
  HEALTH_LOOK,
  healthText,
  homeOf,
  LOOKS,
  lookOf,
  placeOf,
  shortName,
} from '@/lib/drives'
import { sizeText } from '@/lib/files'
import { dayOf } from '@/lib/model'

const props = defineProps<{ drive: Drive; on?: boolean }>()
defineEmits<{ open: []; edit: [] }>()
const d = computed(() => props.drive)
const home = computed(() => homeOf(d.value))
/** "Hard disk, external", "NVMe SSD, inside" or "OneDrive folder". Left out when it only repeats the name. */
const what = computed(() => {
  const { kind, offsite } = d.value
  const id = lookOf(d.value)
  const look = LOOKS[id]
  const disk = ['nvme', 'ssd', 'hdd'].includes(id)
  const text = [
    look ? (kind === 'internal' && !disk ? `${look} folder` : look) : DRIVE_KINDS[kind],
    disk && kind === 'internal' && 'inside',
    disk && kind === 'external' && 'external',
    offsite && 'away from home',
  ]
    .filter(Boolean)
    .join(', ')
  return text === shortName(d.value) ? '' : text
})
const status = computed(() => {
  const { here, host, kind, place, seen_at } = d.value
  const computer = computerName(host)
  if (here)
    return !host ? 'Online' : home.value ? (kind === 'internal' ? '' : 'Plugged in now') : `Connected to ${computer}`
  if (place) return `Kept in: ${place}`
  if (home.value) return props.on ? `Not found there now, last seen ${dayOf(seen_at)}` : ''
  return `Last seen ${dayOf(seen_at)}${host ? ` in ${computer}` : ''}`
})
</script>

<template>
  <div
    class="relative flex items-start gap-4 rounded-xl border bg-card p-4 hover:bg-accent/40 max-[24rem]:gap-3 max-[24rem]:p-3"
  >
    <span
      class="grid h-16 w-20 shrink-0 place-items-center rounded-lg bg-spot p-2 max-[24rem]:h-11 max-[24rem]:w-13 max-[24rem]:p-1"
      ><DriveIcon :drive="d" class="size-full"
    /></span>
    <div class="min-w-0 flex-1 text-sm text-muted-foreground">
      <button
        type="button"
        class="text-left text-lg leading-tight font-bold text-foreground outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
        @click="$emit('open')"
      >
        {{ shortName(d) }}
      </button>
      <p v-if="what" class="text-foreground">{{ what }}</p>
      <p v-if="d.health?.disk" class="wrap-anywhere">{{ d.health.disk }}</p>
      <p v-if="d.host" class="wrap-anywhere">{{ placeOf(d, '').replace(/(.)\/$/, '$1') }}</p>
      <p>{{ d.listing ? `${count(d.files)}, ${sizeText(d.bytes)}` : 'Waiting for its list' }}</p>
      <Badge v-if="d.health" class="mt-1.5" :variant="HEALTH_LOOK[d.health.state]" :title="healthText(d.health)"
        ><HeartPulse />{{ HEALTH[d.health.state] }}</Badge
      >
      <p v-if="status" class="mt-1 flex items-center gap-1.5">
        <i class="size-2.5 shrink-0 rounded-full" :class="d.here ? 'bg-success' : 'bg-muted-foreground'" />{{ status }}
      </p>
    </div>
    <Button
      size="icon"
      variant="ghost"
      class="relative z-1 -mt-1 -mr-2"
      :aria-label="`Edit ${fullName(d)}`"
      @click="$emit('edit')"
      ><Pencil
    /></Button>
  </div>
</template>
