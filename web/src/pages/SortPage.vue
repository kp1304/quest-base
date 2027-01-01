<script setup lang="ts">
// Putting everything under personal, work or both, one by one or many at once.
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import type { Row } from '@/lib/model'
import { AREAS, cap, LINES } from '@/lib/model'
import { goTo } from '@/lib/route'
import { nameOf, putOn, sideOf, sortable, unsorted } from '@/lib/store'

const filter = ref('left')
const search = ref('')
const picked = ref<string[]>([])
const TITLES: Record<string, string> = {
  asset: 'Gear, licences and domains',
  quest: 'Quests',
  upkeep: 'Reminders',
  service: 'Services',
}
const options = computed((): [string, string][] => [
  ['left', `Not sorted yet, ${unsorted.value.length}`],
  ['all', 'Everything'],
])
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  return (filter.value === 'left' ? unsorted.value : sortable.value).filter(
    x => !s || [x.name, x.note, x.kind, nameOf(x.asset)].join(' ').toLowerCase().includes(s),
  )
})
const groups = computed(() =>
  Object.keys(TITLES)
    .map(t => ({ t, rows: rows.value.filter(x => x.t === t) }))
    .filter(g => g.rows.length),
)
const chosen = computed(() => rows.value.filter(x => picked.value.includes(x.id)).map(x => x.id))
const about = (x: Row) =>
  [
    x.t === 'quest'
      ? LINES[x.line]
      : x.t === 'asset'
        ? x.kind === 'license'
          ? 'Licence'
          : cap(x.kind)
        : nameOf(x.asset),
    !x.area && sideOf(x) && `follows ${nameOf(x.asset)}`,
  ]
    .filter(Boolean)
    .join(', ')
const pick = (id: string, on: boolean) => {
  picked.value = on ? [...picked.value, id] : picked.value.filter(i => i !== id)
}
const pickAll = (l: Row[], on: boolean) => {
  const ids = l.map(x => x.id)
  picked.value = [...picked.value.filter(i => !ids.includes(i)), ...(on ? ids : [])]
}
const put = (side: string) => {
  putOn(chosen.value, side)
  picked.value = []
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader
      title="Personal or work"
      description="Reminders and services follow the machine they belong to, so start with your gear."
    />
    <FilterBar v-model:filter="filter" v-model:search="search" :options="options" />
    <EmptyState
      v-if="!groups.length"
      art="quest"
      :title="search ? 'Nothing matches' : 'Everything is sorted'"
      :text="search ? 'Try another search.' : 'New things go on the side you are on.'"
      ><Button v-if="!search" @click="goTo('base')">Back to your base</Button></EmptyState
    >
    <Section v-for="g in groups" :key="g.t" :title="TITLES[g.t]" :description="`${g.rows.length}`">
      <template #action
        ><Button
          size="sm"
          variant="ghost"
          :aria-label="`${g.rows.every(x => picked.includes(x.id)) ? 'Clear' : 'Select all'}: ${TITLES[g.t]}`"
          @click="pickAll(g.rows, !g.rows.every(x => picked.includes(x.id)))"
          >{{ g.rows.every(x => picked.includes(x.id)) ? 'Clear' : 'Select all' }}</Button
        ></template
      >
      <div class="divided">
        <div v-for="x in g.rows" :key="x.id" class="flex flex-wrap items-center gap-x-4 gap-y-2 px-2 py-2">
          <label class="flex min-w-0 flex-1 basis-56 cursor-pointer items-start gap-3"
            ><Checkbox
              class="mt-1"
              :model-value="picked.includes(x.id)"
              @update:model-value="pick(x.id, !!$event)"
            /><span class="min-w-0 wrap-anywhere"
              >{{ x.name }}<span v-if="about(x)" class="block text-sm text-muted-foreground">{{ about(x) }}</span></span
            ></label
          >
          <ToggleGroup
            type="single"
            variant="outline"
            :aria-label="`Side of ${x.name}`"
            :model-value="x.area || ''"
            @update:model-value="$event && putOn([x.id], String($event))"
            ><ToggleGroupItem
              v-for="(l, k) in AREAS"
              :key="k"
              :value="String(k)"
              class="h-9 px-3 data-[state=on]:bg-primary data-[state=on]:text-primary-foreground pointer-coarse:h-11"
              >{{ l }}</ToggleGroupItem
            ></ToggleGroup
          >
        </div>
      </div>
    </Section>
    <div
      v-if="chosen.length"
      class="sticky bottom-24 z-30 mx-auto flex flex-wrap items-center gap-2 rounded-xl border bg-popover p-3 shadow-lg md:bottom-6"
      role="region"
      aria-label="Selected"
    >
      <span class="px-2">{{ chosen.length }} selected</span
      ><Button v-for="(l, k) in AREAS" :key="k" size="sm" @click="put(String(k))">{{ l }}</Button
      ><Button size="sm" variant="ghost" @click="picked = []">Clear</Button>
    </div>
  </div>
</template>
