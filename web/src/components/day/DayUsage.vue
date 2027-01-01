<script setup lang="ts">
// The clock of a day, and what it adds up to: kinds of time, breaks, the longest stretch of work.
import { computed, ref } from 'vue'
import DayClock from '@/components/DayClock.vue'
import { Button } from '@/components/ui/button'
import type { AppTime, Day, Stay, Window } from '@/lib/day'
import {
  appName,
  blocks,
  bounds,
  clockTime,
  groupOf,
  KINDS,
  kindOf,
  placeName,
  quarters,
  ruleOf,
  siteOf,
  span,
} from '@/lib/day'
import { today } from '@/lib/model'
import { places, rules } from '@/lib/store'

const props = defineProps<{
  day: string
  data?: Day
  used: AppTime[]
  total: number
  visits: Stay[]
  /** The one computer you look at, or nothing for all of them. */
  host: string
}>()
const quarter = computed(() =>
  quarters(
    (props.data?.slots || []).filter(a => !props.host || a.host === props.host),
    rules.value,
    x => siteOf(x.app, x.title, x.site) || ruleOf(rules.value, appName(x.app), true)?.label || appName(x.app),
  ),
)
const clocked = computed(() => quarter.value.some(Boolean))
const stretches = computed(() => blocks(quarter.value))
const allStretches = ref(false)
/** Stretches longer than a quarter of an hour, unless you want to see all. */
const listed = computed(() => {
  const long = stretches.value.filter(b => b.to - b.from > 1)
  return allStretches.value || !long.length ? stretches.value : long
})
/** Seconds of work, play and rest. */
const byKind = (l: Window[]) => {
  const o: Record<string, number> = { work: 0, play: 0, rest: 0 }
  for (const x of l) o[kindOf(groupOf(x, rules.value))] += x.seconds
  return o
}
/** An average day, to compare this one with. */
const usual = computed(() => {
  // the other days of these two weeks that have anything
  const d = [...new Set(props.data?.days.map(x => x.day))].filter(x => x !== props.day)
  const sum = byKind((props.data?.days || []).filter(x => x.day !== props.day))
  return d.length >= 3 && !props.host
    ? Object.fromEntries(Object.entries(sum).map(([k, s]) => [k, s / d.length]))
    : null
})
const kinds = computed(() => {
  const now = byKind(props.used)
  return Object.entries(KINDS).map(([k, v]) => {
    const d = usual.value && props.day !== today() ? now[k] - usual.value[k] : 0
    return {
      key: k,
      name: v.name,
      colour: v.colour,
      seconds: now[k],
      note: Math.abs(d) < 600 ? '' : `${span(Math.abs(d))} ${d > 0 ? 'more' : 'less'} than usual`,
    }
  })
})
/** From the first to the last use, and how long nobody was there in between. */
const edges = computed(() => {
  const i = quarter.value.findIndex(Boolean)
  const j = quarter.value.findLastIndex(Boolean) + 1
  return { from: i, to: j, away: Math.max(0, (j - i) * 900 - quarter.value.reduce((n, q) => n + (q?.seconds || 0), 0)) }
})
/** The longest stretch of work. */
const focus = computed(
  () => stretches.value.filter(b => b.kind === 'work').sort((a, b) => b.to - b.from - a.to + a.from)[0],
)
const midnight = computed(() => bounds(props.day).from)
/** The places of one phone, as a ring around the clock. */
const onClock = computed(() => {
  const l = props.visits
  const one = l[0]?.device
  return l
    .filter(s => s.device === one)
    .map(s => ({
      from: (s.from - midnight.value) / 900,
      to: (s.to - midnight.value) / 900,
      name: placeName(s, places.value),
    }))
})
const nowSlot = computed(() =>
  props.day === today() && props.data ? (Date.now() / 1000 - midnight.value) / 900 : null,
)
</script>

<template>
  <p v-if="data && !total" class="text-muted-foreground">
    No computer was used on this day, or it did not send its app time.
  </p>
  <p v-else-if="data && !clocked" class="text-muted-foreground">
    Only totals were kept for this day, so there is no clock.
  </p>
  <div
    v-if="data && total"
    class="grid items-start gap-5"
    :class="clocked && '2xl:grid-cols-[minmax(0,24rem)_minmax(0,1fr)]'"
  >
    <DayClock v-if="clocked" :quarters="quarter" :total="total" :places="onClock" :now="nowSlot" />
    <div class="grid min-w-0 content-start gap-5">
      <dl class="grid grid-cols-2 gap-x-5 gap-y-4">
        <div v-for="k in kinds" :key="k.key">
          <dt class="flex items-center gap-2 text-sm">
            <i class="size-3 shrink-0 rounded-sm" :style="{ background: k.colour }" />{{ k.name }}
          </dt>
          <dd class="text-2xl font-bold">{{ k.seconds ? span(k.seconds) : 'None' }}</dd>
          <dd v-if="k.note" class="text-sm text-muted-foreground">{{ k.note }}</dd>
        </div>
        <div v-if="clocked">
          <dt class="flex items-center gap-2 text-sm">
            <i class="size-3 shrink-0 rounded-sm border bg-muted" />Away in between
          </dt>
          <dd class="text-2xl font-bold">{{ edges.away >= 60 ? span(edges.away) : 'None' }}</dd>
          <dd class="text-sm text-muted-foreground">{{ clockTime(edges.from) }} to {{ clockTime(edges.to) }}</dd>
        </div>
      </dl>
      <template v-if="clocked">
        <p v-if="focus && focus.to - focus.from >= 3">
          Longest stretch of work: <b>{{ span((focus.to - focus.from) * 900) }}</b>, {{ clockTime(focus.from) }} to
          {{ clockTime(focus.to) }}.
        </p>
        <div>
          <ol class="divided">
            <li
              v-for="b in listed"
              :key="b.from"
              class="grid grid-cols-[auto_auto_1fr] items-baseline gap-x-3 border border-transparent py-1.5"
            >
              <i class="size-3 rounded-sm" :style="{ background: KINDS[b.kind].colour }" /><span class="tabular-nums"
                >{{ clockTime(b.from) }} to {{ clockTime(b.to) }}</span
              ><span class="min-w-0 wrap-anywhere"
                >{{ KINDS[b.kind].name }} <span class="text-muted-foreground">{{ b.apps.join(', ') }}</span></span
              >
            </li>
          </ol>
          <Button
            v-if="stretches.length !== listed.length || allStretches"
            variant="ghost"
            size="sm"
            class="mt-1"
            @click="allStretches = !allStretches"
            >{{ allStretches ? 'Hide the short ones' : `Show ${stretches.length - listed.length} shorter` }}</Button
          >
        </div>
      </template>
    </div>
  </div>
</template>
