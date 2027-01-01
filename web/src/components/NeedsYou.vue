<script setup lang="ts">
// Everything that waits for you, from both sides, in one list. Each thing is here once, the most urgent first.
// What is urgent is decided in lib/urgent.ts.
import { TriangleAlert } from '@lucide/vue'
import { computed } from 'vue'
import FoldButton from '@/components/FoldButton.vue'
import ItemRow from '@/components/ItemRow.vue'
import NeedRow from '@/components/NeedRow.vue'
import Section from '@/components/Section.vue'
import SickRow from '@/components/SickRow.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { isFolded } from '@/lib/folds'
import { clock, nudgeOf } from '@/lib/model'
import { area, goTo } from '@/lib/route'
import { diskAsks, hideDisk } from '@/lib/servers'
import { app, putOff, renew, unsorted } from '@/lib/store'
import { needGroups } from '@/lib/urgent'

const summary = computed(
  () => needGroups.value.map(g => `${g.count} ${g.name.toLowerCase()}`).join(', ') || 'Nothing due in the next 30 days',
)
</script>

<template>
  <Section title="Needs you" fold="needs" :summary="summary">
    <template #action><Button variant="ghost" size="sm" @click="goTo('upkeep')">All upkeep</Button></template>
    <p v-if="!needGroups.length" class="px-2 py-3 text-muted-foreground">
      Nothing due in the next 30 days, on either side.
    </p>
    <div v-for="g in needGroups" :key="g.id" class="not-first:mt-3">
      <h3 class="px-2 text-sm font-bold" :class="g.id === 'now' ? 'text-destructive' : 'text-muted-foreground'">
        <FoldButton :id="`needs-${g.id}`">{{ g.name }} ({{ g.count }})</FoldButton>
      </h3>
      <template v-if="!isFolded(`needs-${g.id}`)">
        <div class="divided">
          <template v-for="x in g.list" :key="x.id">
            <SickRow v-if="x.kind === 'drive'" :drive="x.drive" />
            <Item v-else-if="x.kind === 'standby'" size="sm" class="px-2 py-1.5">
              <ItemContent class="gap-0 py-1"
                ><ItemTitle class="text-base font-normal"
                  ><TriangleAlert class="size-5 shrink-0 text-warning" />The standby has no new copy</ItemTitle
                ><ItemDescription class="line-clamp-none"
                  >{{
                    app.standby?.good
                      ? `Its last good one is of ${clock(app.standby.good)}.`
                      : 'It has no good copy yet.'
                  }}
                  {{
                    app.standby?.error
                      ? `It says: ${app.standby.error}.`
                      : 'It may be off, or cannot reach this server.'
                  }}</ItemDescription
                ></ItemContent
              >
            </Item>
            <div v-else-if="x.kind === 'machine'" class="border-t border-transparent">
              <NeedRow :item="x.item" show-side />
              <div v-if="diskAsks(x.item)" class="px-2 pb-3">
                <Button
                  size="sm"
                  variant="secondary"
                  :aria-label="`Hide the disk warning of ${x.item.name}`"
                  @click="hideDisk(x.item, true)"
                  >Hide disk warning</Button
                >
              </div>
            </div>
            <div v-else class="border-t border-transparent">
              <ItemRow :item="x.item" show-side />
              <div v-if="nudgeOf(x.item)" class="flex flex-wrap gap-2 px-2 pb-3">
                <Button
                  v-if="x.item.every || x.item.t === 'upkeep'"
                  size="sm"
                  :aria-label="`${x.item.t === 'upkeep' ? 'Mark done' : 'I renewed it'}: ${x.item.name}`"
                  @click="renew(x.item.id)"
                  >{{ x.item.t === 'upkeep' ? 'Mark done' : 'I renewed it' }}</Button
                >
                <Button size="sm" variant="secondary" :aria-label="`Later: ${x.item.name}`" @click="putOff(x.item.id)"
                  >Later</Button
                >
              </div>
            </div>
          </template>
        </div>
        <Button v-if="g.more" variant="ghost" size="sm" @click="goTo(g.page)">{{ g.more }} more</Button>
      </template>
    </div>
    <Item v-if="unsorted.length" size="sm" class="mt-4 bg-muted px-3">
      <ItemContent class="min-w-48 gap-0"
        ><ItemTitle class="text-base font-normal"
          >{{ unsorted.length }} {{ unsorted.length > 1 ? 'things are' : 'thing is' }} not sorted yet</ItemTitle
        ><ItemDescription class="line-clamp-none">{{
          area === 'work'
            ? 'They are only in Personal for now. Choose what belongs to work, and it moves here.'
            : 'They stay in Personal until you move them to work.'
        }}</ItemDescription></ItemContent
      >
      <ItemActions
        ><Button size="sm" variant="secondary" @click="goTo('sort')">{{
          area === 'work' ? 'Choose what is work' : 'Sort them'
        }}</Button></ItemActions
      >
    </Item>
  </Section>
</template>
