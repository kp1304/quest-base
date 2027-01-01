<script setup lang="ts">
// App time: what your computers were used for, the most used app first. Press one to see what was in it.
import { Monitor } from '@lucide/vue'
import { computed, ref } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import type { AppTime, Day } from '@/lib/day'
import { appsOf, byGroup, GROUPS, inside, span } from '@/lib/day'
import { rules } from '@/lib/store'
import { openDialog } from '@/lib/ui'
import AppDetails from './AppDetails.vue'

const props = defineProps<{ data: Day; used: AppTime[]; total: number; several: boolean }>()
const groups = computed(() => byGroup(props.used, rules.value))
const list = computed(() => appsOf(props.used, rules.value))
const open = ref('')
const more = ref(false)
</script>

<template>
  <Section
    title="App time"
    :description="
      total
        ? `${span(total)} at your computer${several ? 's' : ''}`
        : data.hosts.some(h => h.seen)
          ? 'No app time on this day.'
          : ''
    "
  >
    <EmptyState
      v-if="!total && !data.hosts.some(h => h.seen)"
      art="desktop"
      title="No computer sends app time yet"
      text="It needs ActivityWatch, a free program that keeps the record on the computer itself."
    >
      <Button @click="openDialog('watch')"><Monitor />Set it up</Button>
    </EmptyState>
    <template v-else-if="total">
      <div class="mx-2 flex h-5 gap-0.5 overflow-hidden rounded-md" aria-hidden="true">
        <span
          v-for="g in groups"
          :key="g.group"
          :style="{ width: (g.seconds / total) * 100 + '%', background: GROUPS[g.group].colour }"
        />
      </div>
      <ul class="mx-2 mt-3 flex flex-wrap gap-x-5 gap-y-1 text-sm">
        <li v-for="g in groups" :key="g.group" class="flex items-center gap-2">
          <i class="size-3 rounded-sm" :style="{ background: GROUPS[g.group].colour }" />{{ GROUPS[g.group].name }}
          <span class="text-muted-foreground">{{ span(g.seconds) }}</span>
        </li>
      </ul>
      <div class="mt-3 divided">
        <div
          v-for="a in more ? list : list.slice(0, 10)"
          :key="a.app"
          class="rounded-md border border-transparent px-2 py-2"
        >
          <button
            type="button"
            class="grid w-full grid-cols-[1fr_auto] items-center gap-x-3 gap-y-1 rounded-md text-left outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
            :aria-expanded="open === a.app"
            @click="open = open === a.app ? '' : a.app"
          >
            <span class="min-w-0 wrap-anywhere">{{ a.name }}</span><span class="text-sm text-muted-foreground">{{
              span(a.seconds)
            }}</span>
            <span v-if="a.sites.length" class="col-span-2 text-sm text-muted-foreground wrap-anywhere">{{
              inside(a.sites)
            }}</span>
            <span class="col-span-2 flex h-2 gap-px overflow-hidden rounded-sm bg-muted" aria-hidden="true"
              ><i
                v-for="g in a.groups"
                :key="g.group"
                class="block"
                :style="{ width: (g.seconds / list[0].seconds) * 100 + '%', background: GROUPS[g.group].colour }"
            /></span>
          </button>
          <AppDetails v-if="open === a.app" :app="a" />
        </div>
      </div>
      <Button v-if="list.length > 10" variant="ghost" size="sm" class="mt-1" @click="more = !more">{{
        more ? 'Show less' : `Show ${list.length - 10} more`
      }}</Button>
    </template>
  </Section>
</template>
