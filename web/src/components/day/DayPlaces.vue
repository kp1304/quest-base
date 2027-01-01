<script setup lang="ts">
// Where you were: a map, and the places of this day in order.
import { MapPin, Smartphone } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import LeafletMap from '@/components/LeafletMap.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Day, Stay } from '@/lib/day'
import { bounds, hm, placeAt, placeName, span } from '@/lib/day'
import { dayOf, today } from '@/lib/model'
import { fail, places } from '@/lib/store'
import { openDialog } from '@/lib/ui'

const props = defineProps<{ day: string; data: Day; visits: Stay[] }>()

/** Every place ever, when you asked for that. Otherwise the map shows this day. */
const all = ref<{ lat: number; lon: number; n: number; first: number; last: number }[]>()
const range = computed(() => bounds(props.day))
const phone = (id: string) => props.data.trackers.find(t => t.id === id)?.name || 'A phone'
const many = computed(() => new Set(props.data.points.map(p => p.device)).size > 1)
const nameAt = (s: { lat: number; lon: number }) => placeName(s, places.value)
const lines = computed(() =>
  [...new Set(props.data.points.map(p => p.device))].map(d =>
    props.data.points
      .filter(p => p.device === d && p.at >= range.value.from && p.at < range.value.to && (p.acc ?? 0) <= 1000)
      .sort((a, b) => a.at - b.at),
  ),
)
const pins = computed(() =>
  all.value
    ? all.value.map(p => ({
        lat: p.lat,
        lon: p.lon,
        label: `${nameAt(p)}, ${dayOf(p.first)} to ${dayOf(p.last)}`,
        size: Math.min(16, 4 + Math.log2(p.n + 1)),
      }))
    : props.visits.map(s => ({
        lat: s.lat,
        lon: s.lon,
        label: `${nameAt(s)}, ${hm(s.from)} to ${s.open ? 'now' : hm(s.to)}`,
      })),
)
const when = (s: Stay) =>
  `${s.from <= range.value.from ? 'Since midnight' : hm(s.from)} to ${s.open && props.day === today() ? 'now' : s.to >= range.value.to ? 'midnight' : hm(s.to)}, ${span(s.to - s.from)}`
const show = async () => {
  if (all.value) return void (all.value = undefined)
  try {
    all.value = await api({ op: 'everywhere', devices: props.data.trackers.map(t => t.id) })
  } catch (x) {
    fail(x)
  }
}
const namePlace = (s: Stay) =>
  openDialog(
    'place',
    JSON.stringify({ id: placeAt(s, places.value)?.id || '', lat: +s.lat.toFixed(6), lon: +s.lon.toFixed(6) }),
  )
</script>

<template>
  <Section
    title="Where you were"
    :description="
      all
        ? 'Every place you have been. Bigger means more often.'
        : visits.length
          ? ''
          : 'Nothing was reported on this day.'
    "
  >
    <template v-if="data.trackers.some(t => t.points)" #action
      ><Button variant="ghost" size="sm" @click="show">{{
        all ? 'Back to this day' : 'All places ever'
      }}</Button></template
    >
    <EmptyState
      v-if="!data.trackers.length"
      art="phone"
      title="No phone connected yet"
      text="A free app on your phone can report where it is, a few times per trip."
    >
      <Button @click="openDialog('track')"><Smartphone />Connect a phone</Button>
    </EmptyState>
    <template v-else>
      <LeafletMap
        v-if="pins.length"
        :pins="pins"
        :lines="all ? [] : lines"
        :label="all ? 'Map of every place' : `Map of ${day}`"
      />
      <div v-if="!all" class="mt-2 divided">
        <Item v-for="s in visits" :key="s.device + s.from" size="sm" class="px-2">
          <ItemContent class="min-w-0"
            ><ItemTitle class="text-base wrap-anywhere">{{ nameAt(s) }}</ItemTitle
            ><ItemDescription>{{ when(s) }}{{ many ? `, ${phone(s.device)}` : '' }}</ItemDescription></ItemContent
          >
          <ItemActions
            ><Button size="sm" variant="ghost" @click="namePlace(s)"
              ><MapPin />{{ placeAt(s, places) ? 'Rename' : 'Name it' }}</Button
            ></ItemActions
          >
        </Item>
      </div>
    </template>
  </Section>
</template>
