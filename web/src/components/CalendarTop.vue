<script setup lang="ts">
// Your calendar on the dashboard: 5 days back, 25 ahead. Press a day to see only that one.
import { CalendarPlus, MapPin, Smartphone } from '@lucide/vue'
import { computed, ref, watch } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import FoldButton from '@/components/FoldButton.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import type { Shown } from '@/lib/calendar'
import { calendar, grid, next, shown, weekday } from '@/lib/calendar'
import { isFolded } from '@/lib/folds'
import { goTo } from '@/lib/route'
import { openDialog } from '@/lib/ui'

const SHOW = 8
const day = ref('')
const all = ref(false)
watch(
  () => [calendar.side, calendar.day],
  () => {
    day.value = ''
    all.value = false
  },
)
const byDay = (l: Shown[]) => {
  const m = new Map<string, Shown[]>()
  for (const e of l) m.set(e.day, [...(m.get(e.day) || []), e])
  return [...m].map(([day, list]) => ({ day, list }))
}
const on = computed(() => new Map(byDay(shown.value).map(d => [d.day, d.list])))
const past = computed(() => shown.value.filter(e => e.past))
const groups = computed(() =>
  day.value
    ? [{ id: 'day', name: '', days: [{ day: day.value, list: on.value.get(day.value) || [] }] }]
    : [
        { id: 'next', name: '', days: byDay(all.value ? next.value : next.value.slice(0, SHOW)) },
        { id: 'past', name: `Last 5 days (${past.value.length})`, days: byDay(past.value).reverse() },
      ].filter(g => g.id === 'next' || g.days.length),
)
const month = (d: string) => new Date(`${d}T12:00`).toLocaleDateString('en', { month: 'short' })
const many = (n: number) => `${n} event${n === 1 ? '' : 's'}`
const label = (d: string) => `${weekday(d)} ${d}, ${many(on.value.get(d)?.length || 0)}`
const summary = computed(() => {
  const e = next.value[0]
  return e ? `${weekday(e.day)}: ${e.name || 'Busy'}` : 'Nothing in the next 25 days'
})
const web = computed(() => `${calendar.base}/index.php/apps/calendar`)
</script>

<template>
  <Section title="Calendar" fold="calendar" :summary="summary">
    <template v-if="calendar.on" #action>
      <Button variant="ghost" size="sm" @click="openDialog('calendar')"
        ><Smartphone class="max-sm:hidden" />My devices</Button
      >
      <Button variant="ghost" size="sm" as="a" :href="web" target="_blank" rel="noopener noreferrer"
        ><CalendarPlus class="max-sm:hidden" />Add event</Button
      >
    </template>
    <EmptyState
      v-if="!calendar.on && !calendar.trouble"
      art="server"
      title="No calendar yet"
      text="Connect your Nextcloud, and its calendars show up here. Your phones and computers can use the same ones."
      ><Button @click="goTo('files')">Connect Nextcloud</Button></EmptyState
    >
    <template v-else>
      <p v-if="calendar.trouble" role="status" class="mb-2 px-2 text-warning">
        The calendar could not be read: {{ calendar.trouble }}.
      </p>
      <div v-if="calendar.on" class="grid grid-cols-7 gap-1 px-2">
        <span
          v-for="d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']"
          :key="d"
          class="text-center text-xs text-muted-foreground"
          aria-hidden="true"
          >{{ d }}</span
        >
        <span v-for="n in grid.blanks" :key="'b' + n" />
        <button
          v-for="(d, i) in grid.days"
          :key="d"
          type="button"
          :aria-pressed="d === day"
          :aria-label="label(d)"
          :title="label(d)"
          class="grid h-12 min-w-0 content-between rounded-md border p-1 text-left outline-none hover:bg-accent/40 focus-visible:ring-3 focus-visible:ring-ring/50 aria-pressed:border-primary aria-pressed:bg-accent"
          :class="[d < calendar.day && 'opacity-60', d === calendar.day && 'border-ring bg-muted']"
          @click="day = day === d ? '' : d"
        >
          <span class="truncate text-sm leading-none" :class="d === calendar.day && 'font-bold'"
            >{{ +d.slice(8)
            }}<span v-if="i === 0 || d.endsWith('-01')" class="ml-1 max-sm:hidden">{{ month(d) }}</span></span
          >
          <span class="flex gap-0.5"
            ><i
              v-for="e in (on.get(d) || []).slice(0, 4)"
              :key="e.id"
              class="h-2 min-w-0 flex-1 rounded-[2px]"
              :style="{ background: e.colour }"
          /></span>
        </button>
      </div>
      <div v-for="g in calendar.on ? groups : []" :key="g.id" class="@container mt-3">
        <h3 v-if="g.name" class="px-2 text-sm font-bold text-muted-foreground">
          <FoldButton id="calendar-past">{{ g.name }}</FoldButton>
        </h3>
        <template v-if="g.id !== 'past' || !isFolded('calendar-past')">
          <p v-if="!g.days.some(d => d.list.length)" class="px-2 py-2 text-muted-foreground">
            {{ day ? `Nothing on ${day}.` : 'Nothing in the next 25 days.' }}
          </p>
          <div
            v-for="d in g.days.filter(d => d.list.length)"
            :key="d.day"
            class="grid gap-x-3 px-2 py-2 @md:grid-cols-[7.5rem_minmax(0,1fr)]"
          >
            <p>
              <span class="font-bold">{{ weekday(d.day) }}</span>
              <span class="text-sm whitespace-nowrap text-muted-foreground @md:block">{{ d.day }}</span>
            </p>
            <ul class="grid gap-2">
              <li v-for="e in d.list" :key="e.id" class="grid grid-cols-[auto_minmax(0,1fr)] gap-x-2">
                <i class="my-1 w-1 rounded-full" :style="{ background: e.colour }" aria-hidden="true" />
                <div class="min-w-0 wrap-anywhere">
                  <p>{{ e.name || 'Busy' }}</p>
                  <p class="text-sm text-muted-foreground">
                    {{ e.time }}<template v-if="e.calendar">, {{ e.calendar }}</template>
                  </p>
                  <p v-if="e.place" class="text-sm text-muted-foreground">
                    <MapPin class="inline size-3.5" aria-hidden="true" /> {{ e.place }}
                  </p>
                </div>
              </li>
            </ul>
          </div>
        </template>
        <Button v-if="g.id === 'next' && next.length > SHOW" variant="ghost" size="sm" @click="all = !all">{{
          all ? 'Show fewer' : `${next.length - SHOW} more`
        }}</Button>
      </div>
      <Button v-if="day" variant="ghost" size="sm" class="mt-1" @click="day = ''">Show all days</Button>
    </template>
  </Section>
</template>
