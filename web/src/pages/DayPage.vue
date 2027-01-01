<script setup lang="ts">
// My day: where you were and what your computers were used for. Everything here is reported by
// your own devices; this page only shows it and lets you name things.
import { ChevronLeft, ChevronRight, Download, Monitor, Smartphone, Trash2 } from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import DateInput from '@/components/DateInput.vue'
import DayApps from '@/components/day/DayApps.vue'
import DayPlaces from '@/components/day/DayPlaces.vue'
import DayUsage from '@/components/day/DayUsage.vue'
import DayCalendar from '@/components/DayCalendar.vue'
import EmptyState from '@/components/EmptyState.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import type { Day, Month } from '@/lib/day'
import { bounds, cells, daysIn, move, stays } from '@/lib/day'
import { download } from '@/lib/download'
import { dayOf, isDate, today } from '@/lib/model'
import { app, fail, hostHere, rules, say, trackerHere } from '@/lib/store'
import { confirm, openDialog, ui } from '@/lib/ui'

const day = ref(today())
const typed = ref(day.value)
const data = ref<Day>()
watch(typed, d => {
  if (isDate(d)) day.value = d
})
watch(day, d => {
  typed.value = d
  month.value = d.slice(0, 7)
  load()
})
// Phones and computers of the side you are on.
const mine_ = ref<{ devices: string[]; hosts: string[] }>({ devices: [], hosts: [] })
const onlyHere = (j: any) => {
  const seen = [...new Set([...j.apps, ...j.days, ...j.slots, ...j.hosts].map((x: any) => x.host))] as string[]
  const hosts = seen.filter(hostHere)
  const trackers = j.trackers.filter(trackerHere)
  const devices = trackers.map((t: any) => t.id)
  const h = (x: any) => hosts.includes(x.host)
  mine_.value = { devices, hosts }
  return {
    ...j,
    trackers,
    points: j.points.filter((p: any) => devices.includes(p.device)),
    apps: j.apps.filter(h),
    days: j.days.filter(h),
    slots: j.slots.filter(h),
    hosts: j.hosts.filter(h),
  }
}
let asked = 0
const load = async () => {
  if (app.mode !== 'server') return
  const mine = ++asked
  try {
    const j = await api({ op: 'day', day: day.value, ...bounds(day.value) })
    if (mine === asked) data.value = onlyHere(j)
  } catch (x) {
    if (mine === asked) fail(x)
  }
}
/* the calendar: the month you look at, which can be another one than that of the day */
const month = ref(day.value.slice(0, 7))
const kept = ref<Month>()
let askedMonth = 0
const loadMonth = async () => {
  if (app.mode !== 'server') return
  const mine = ++askedMonth
  const l = daysIn(month.value)
  try {
    const j = await api({ op: 'month', day: l[0], starts: [...l.map(d => bounds(d).from), bounds(l.at(-1)!).to] })
    if (mine === askedMonth) kept.value = j
  } catch (x) {
    if (mine === askedMonth) fail(x)
  }
}
watch(month, loadMonth)
// A computer sent something new.
watch(
  () => data.value?.hosts.map(h => h.seen).join(),
  (_, old) => {
    if (old !== undefined && month.value === today().slice(0, 7)) loadMonth()
  },
)
const calendar = computed(() =>
  cells(
    month.value,
    kept.value,
    h => (oneHost.value ? h === oneHost.value : hostHere(h)),
    mine_.value.devices,
    rules.value,
  ),
)
const began = computed(
  () =>
    [
      ...(kept.value?.first.hosts || []).filter(h => hostHere(h.host)).map(h => h.day),
      ...(kept.value?.first.devices || [])
        .filter(d => d.at && mine_.value.devices.includes(d.device))
        .map(d => dayOf(d.at!)),
    ].sort()[0] || '',
)

let timer = 0
onMounted(() => {
  load()
  loadMonth()
  timer = window.setInterval(() => {
    if (!document.hidden && day.value === today()) load()
  }, 60000)
})
onUnmounted(() => clearInterval(timer))
watch(
  () => ui.dialog,
  d => {
    if (!d) {
      load()
      loadMonth()
    }
  },
)

const visits = computed(() => {
  const { from, to } = bounds(day.value)
  return data.value ? stays(data.value.points, from, to) : []
})

/* which computer you look at */
const host = ref('')
const hosts = computed(() =>
  [
    ...new Set([...(kept.value?.first.hosts || []), ...(data.value?.apps || [])].map(x => x.host).filter(hostHere)),
  ].sort(),
)
/** A computer that is not in the list, for example after changing sides, counts as all of them. */
const oneHost = computed(() => (hosts.value.includes(host.value) ? host.value : ''))
const used = computed(() => (data.value?.apps || []).filter(a => !oneHost.value || a.host === oneHost.value))
const total = computed(() => used.value.reduce((n, a) => n + a.seconds, 0))

const wipe = async () => {
  if (
    await confirm({
      title: `Delete ${day.value}?`,
      text: 'The places and app time of this day are removed for good, for every device on this side. This cannot be undone.',
      yes: 'Delete this day',
      danger: true,
    })
  )
    api({ op: 'day_delete', ...mine_.value, day: day.value, ...bounds(day.value) }).then(() => {
      say(`Deleted ${day.value}.`)
      load()
      loadMonth()
    }, fail)
}
const csv = async () => {
  try {
    const j = await api({ op: 'places_csv', devices: mine_.value.devices })
    download(`places-${today()}.csv`, j.csv, 'text/csv')
  } catch (x) {
    fail(x)
  }
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="My day">
      <template v-if="app.mode === 'server'">
        <Button variant="secondary" @click="openDialog('track')"><Smartphone />Phones</Button>
        <Button variant="secondary" @click="openDialog('watch')"><Monitor />App time</Button>
      </template>
    </PageHeader>
    <EmptyState
      v-if="app.mode !== 'server'"
      art="server"
      title="This page needs your own server"
      text="Places and app time are only kept there, never here."
    />
    <template v-else>
      <Section
        title="Your days"
        :description="began ? `Kept since ${began}. Choose a day to see what you were doing.` : ''"
      >
        <template v-if="hosts.length > 1" #action
          ><NativeSelect v-model="host" aria-label="Computer"
            ><option value="">All computers</option>
            <option v-for="h in hosts" :key="h" :value="h">{{ h }}</option></NativeSelect
          ></template
        >
        <div class="grid items-start gap-x-8 gap-y-6 px-2 lg:grid-cols-[minmax(0,26rem)_minmax(0,1fr)]">
          <DayCalendar v-model:day="day" v-model:month="month" :days="calendar" :first="began" :last="today()" />
          <div class="grid min-w-0 gap-5">
            <div class="flex flex-wrap items-center gap-2">
              <Button variant="secondary" size="icon" aria-label="Day before" @click="day = move(day, -1)"
                ><ChevronLeft
              /></Button>
              <DateInput v-model="typed" aria-label="Day" class="w-40" />
              <Button
                variant="secondary"
                size="icon"
                aria-label="Day after"
                :disabled="day >= today()"
                @click="day = move(day, 1)"
                ><ChevronRight
              /></Button>
              <Button v-if="day !== today()" variant="ghost" @click="day = today()">Today</Button>
            </div>
            <DayUsage :day="day" :data="data" :used="used" :total="total" :visits="visits" :host="oneHost" />
          </div>
        </div>
      </Section>

      <div v-if="data" class="grid items-start gap-5 xl:grid-cols-2">
        <DayPlaces :day="day" :data="data" :visits="visits" />

        <DayApps :data="data" :used="used" :total="total" :several="hosts.length > 1 && !oneHost" />
      </div>
      <div v-if="data" class="flex flex-wrap gap-2">
        <Button v-if="data.trackers.some(t => t.points)" variant="ghost" size="sm" @click="csv"
          ><Download />Download all places</Button
        >
        <Button v-if="visits.length || total" variant="ghost" size="sm" @click="wipe"><Trash2 />Delete this day</Button>
      </div>
    </template>
  </div>
</template>
