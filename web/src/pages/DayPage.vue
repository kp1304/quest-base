<script setup lang="ts">
// My day: where you were and what your computers were used for. Everything here is reported by
// your own devices; this page only shows it and lets you name things.
import { ChevronLeft, ChevronRight, Download, MapPin, Monitor, Smartphone, Trash2 } from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import DayCalendar from '@/components/DayCalendar.vue'
import DayClock from '@/components/DayClock.vue'
import DateInput from '@/components/DateInput.vue'
import EmptyState from '@/components/EmptyState.vue'
import LeafletMap from '@/components/LeafletMap.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import type { AppTime, Day, Month, Stay, Window } from '@/lib/day'
import {
  appName,
  blocks,
  bounds,
  byGroup,
  cells,
  clockTime,
  daysIn,
  GROUPS,
  groupOf,
  hm,
  KINDS,
  isBrowser,
  kindOf,
  move,
  pageOf,
  placeAt,
  quarters,
  siteOf,
  span,
  stays,
  windowName,
} from '@/lib/day'
import { clean, dayOf, hash, isDate, today } from '@/lib/model'
import { app, change, fail, hostHere, places, rules, say, trackerHere } from '@/lib/store'
import { confirm, openDialog, ui } from '@/lib/ui'

const day = ref(today())
const typed = ref(day.value)
const data = ref<Day>()
const all = ref<{ lat: number; lon: number; n: number; first: number; last: number }[]>()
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
    h => (hosts.value.includes(host.value) ? h === host.value : hostHere(h)),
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

/* places */
const range = computed(() => bounds(day.value))
const visits = computed(() => (data.value ? stays(data.value.points, range.value.from, range.value.to) : []))
const phone = (id: string) => data.value?.trackers.find(t => t.id === id)?.name || 'A phone'
const many = computed(() => new Set(data.value?.points.map(p => p.device)).size > 1)
const nameAt = (s: { lat: number; lon: number }) => placeAt(s, places.value)?.name || 'Unnamed place'
const lines = computed(() =>
  [...new Set(data.value?.points.map(p => p.device))].map(d =>
    data
      .value!.points.filter(
        p => p.device === d && p.at >= range.value.from && p.at < range.value.to && (p.acc ?? 0) <= 1000,
      )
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
    : visits.value.map(s => ({
        lat: s.lat,
        lon: s.lon,
        label: `${nameAt(s)}, ${hm(s.from)} to ${s.open ? 'now' : hm(s.to)}`,
      })),
)
const when = (s: Stay) =>
  `${s.from <= range.value.from ? 'Since midnight' : hm(s.from)} to ${s.open && day.value === today() ? 'now' : s.to >= range.value.to ? 'midnight' : hm(s.to)}, ${span(s.to - s.from)}`
const show = async () => {
  if (all.value) return void (all.value = undefined)
  try {
    all.value = await api({ op: 'everywhere', devices: mine_.value.devices })
  } catch (x) {
    fail(x)
  }
}
const namePlace = (s: Stay) =>
  openDialog(
    'place',
    JSON.stringify({ id: placeAt(s, places.value)?.id || '', lat: +s.lat.toFixed(6), lon: +s.lon.toFixed(6) }),
  )

/* apps */
const host = ref('')
const hosts = computed(() =>
  [
    ...new Set([...(kept.value?.first.hosts || []), ...(data.value?.apps || [])].map(x => x.host).filter(hostHere)),
  ].sort(),
)
const used = computed(() =>
  (data.value?.apps || []).filter(a => !hosts.value.includes(host.value) || a.host === host.value),
)
const total = computed(() => used.value.reduce((n, a) => n + a.seconds, 0))
const groups = computed(() => byGroup(used.value, rules.value))
const open = ref('')
const more = ref(false)
// The same app counts as one, whatever each computer calls it.
const list = computed(() => {
  interface Row {
    app: string
    name: string
    raw: Set<string>
    seconds: number
    used: AppTime[]
  }
  const m = new Map<string, Row>()
  for (const a of used.value) {
    const app = appName(a.app)
    const x: Row = m.get(app) || { app, name: ruleOf(app, true)?.label || app, raw: new Set(), seconds: 0, used: [] }
    x.seconds += a.seconds
    x.raw.add(a.app)
    x.used.push(a)
    m.set(app, x)
  }
  return [...m.values()]
    .sort((a, b) => b.seconds - a.seconds)
    .map(x => ({
      ...x,
      groups: byGroup(x.used, rules.value),
      sites: isBrowser(x.used[0].app) ? sitesOf(x.used) : [],
      titles: titlesOf(x.used, 25),
    }))
})
// The windows of an app, or the pages of a site, with what your AI said about them.
const titlesOf = (l: AppTime[], n: number, site = '') => {
  const m = new Map<string, { name: string; seconds: number; about: string; channel: string; one: AppTime }>()
  for (const a of l) {
    const t = windowName(a.title, a.app)
    if (!t) continue
    const name = site ? pageOf(t, site) : t
    const x = m.get(name) || { name, seconds: 0, about: '', channel: '', one: a }
    x.seconds += a.seconds
    x.about ||= a.about || ''
    x.channel ||= a.channel || ''
    m.set(name, x)
  }
  return [...m.values()].sort((a, b) => b.seconds - a.seconds).slice(0, n)
}
const sitesOf = (l: AppTime[]) => {
  const m = new Map<string, AppTime[]>()
  for (const a of l) {
    const w = siteOf(a.app, a.title, a.site)
    m.set(w, [...(m.get(w) || []), a])
  }
  return [...m]
    .map(([name, used]) => ({
      name,
      used,
      seconds: used.reduce((n, x) => n + x.seconds, 0),
      group: byGroup(used, rules.value).sort((a, b) => b.seconds - a.seconds)[0].group,
      pages: titlesOf(used, 6, name),
      channels: channelsOf(used),
    }))
    .sort((a, b) => b.seconds - a.seconds)
}
const channelsOf = (l: AppTime[]) => {
  const m = new Map<string, number>()
  for (const a of l) if (a.channel) m.set(a.channel, (m.get(a.channel) || 0) + a.seconds)
  return [...m].map(([name, seconds]) => ({ name, seconds })).sort((a, b) => b.seconds - a.seconds)
}
const inside = (l: { name: string; seconds: number }[]) =>
  l
    .slice(0, 3)
    .map(x => `${x.name} ${span(x.seconds)}`)
    .join(', ') + (l.length > 3 ? `, and ${l.length - 3} more` : '')
const ruleOf = (name: string, whole: boolean) =>
  rules.value.find(r => r.name.toLowerCase() === name.toLowerCase() && !!r.whole === whole)
const setRule = (name: string, whole: boolean, to: { group?: string; label?: string }, message: string) => {
  const old = ruleOf(name, whole)
  const n = { group: old?.group || '', label: old?.label || '', ...to }
  change(
    [
      [
        old?.id || 'app-' + hash((whole ? 'app:' : '') + name.toLowerCase()),
        n.group || n.label ? clean('app', { name, whole, ...n }) : null,
      ],
    ],
    message,
  )
}
const setGroup = (name: string, whole: boolean, group: string) =>
  setRule(
    name,
    whole,
    { group },
    group ? `${name} now counts as ${GROUPS[group].name}, on every day.` : `${name} is sorted automatically again.`,
  )
const rename = (app: string, to: string) => {
  const label = to.trim() === app ? '' : to.trim()
  if (label !== (ruleOf(app, true)?.label || ''))
    setRule(app, true, { label }, label ? `${app} is now called ${label}.` : `${app} has its own name again.`)
}
/* the clock, and what it adds up to */
const quarter = computed(() =>
  quarters(
    (data.value?.slots || []).filter(a => !hosts.value.includes(host.value) || a.host === host.value),
    rules.value,
    x => siteOf(x.app, x.title, x.site) || ruleOf(appName(x.app), true)?.label || appName(x.app),
  ),
)
const clocked = computed(() => quarter.value.some(Boolean))
const stretches = computed(() => blocks(quarter.value))
const allStretches = ref(false)
const listed = computed(() => {
  const long = stretches.value.filter(b => b.to - b.from > 1)
  return allStretches.value || !long.length ? stretches.value : long
})
const byKind = (l: Window[]) => {
  const o: Record<string, number> = { work: 0, play: 0, rest: 0 }
  for (const x of l) o[kindOf(groupOf(x, rules.value))] += x.seconds
  return o
}
const usual = computed(() => {
  // the other days of these two weeks that have anything
  const d = [...new Set(data.value?.days.map(x => x.day))].filter(x => x !== day.value)
  const sum = byKind((data.value?.days || []).filter(x => x.day !== day.value))
  return d.length >= 3 && !hosts.value.includes(host.value)
    ? Object.fromEntries(Object.entries(sum).map(([k, s]) => [k, s / d.length]))
    : null
})
const kinds = computed(() => {
  const now = byKind(used.value)
  return Object.entries(KINDS).map(([k, v]) => {
    const d = usual.value && day.value !== today() ? now[k] - usual.value[k] : 0
    return {
      key: k,
      name: v.name,
      colour: v.colour,
      seconds: now[k],
      note: Math.abs(d) < 600 ? '' : `${span(Math.abs(d))} ${d > 0 ? 'more' : 'less'} than usual`,
    }
  })
})
const edges = computed(() => {
  const i = quarter.value.findIndex(Boolean)
  const j = quarter.value.findLastIndex(Boolean) + 1
  return { from: i, to: j, away: Math.max(0, (j - i) * 900 - quarter.value.reduce((n, q) => n + (q?.seconds || 0), 0)) }
})
const focus = computed(
  () => stretches.value.filter(b => b.kind === 'work').sort((a, b) => b.to - b.from - a.to + a.from)[0],
)
const onClock = computed(() => {
  const l = visits.value
  const one = l[0]?.device
  return l
    .filter(s => s.device === one)
    .map(s => ({ from: (s.from - range.value.from) / 900, to: (s.to - range.value.from) / 900, name: nameAt(s) }))
})
const nowSlot = computed(() =>
  day.value === today() && data.value ? (Date.now() / 1000 - range.value.from) / 900 : null,
)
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
    const a = document.createElement('a')
    a.href = URL.createObjectURL(new Blob([j.csv], { type: 'text/csv' }))
    a.download = `places-${today()}.csv`
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 5000)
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
                    <dd class="text-sm text-muted-foreground">
                      {{ clockTime(edges.from) }} to {{ clockTime(edges.to) }}
                    </dd>
                  </div>
                </dl>
                <template v-if="clocked">
                  <p v-if="focus && focus.to - focus.from >= 3">
                    Longest stretch of work: <b>{{ span((focus.to - focus.from) * 900) }}</b>,
                    {{ clockTime(focus.from) }} to {{ clockTime(focus.to) }}.
                  </p>
                  <div>
                    <ol class="divided">
                      <li
                        v-for="b in listed"
                        :key="b.from"
                        class="grid grid-cols-[auto_auto_1fr] items-baseline gap-x-3 border border-transparent py-1.5"
                      >
                        <i class="size-3 rounded-sm" :style="{ background: KINDS[b.kind].colour }" /><span
                          class="tabular-nums"
                          >{{ clockTime(b.from) }} to {{ clockTime(b.to) }}</span
                        ><span class="min-w-0 wrap-anywhere"
                          >{{ KINDS[b.kind].name }}
                          <span class="text-muted-foreground">{{ b.apps.join(', ') }}</span></span
                        >
                      </li>
                    </ol>
                    <Button
                      v-if="stretches.length !== listed.length || allStretches"
                      variant="ghost"
                      size="sm"
                      class="mt-1"
                      @click="allStretches = !allStretches"
                      >{{
                        allStretches ? 'Hide the short ones' : `Show ${stretches.length - listed.length} shorter`
                      }}</Button
                    >
                  </div>
                </template>
              </div>
            </div>
          </div>
        </div>
      </Section>

      <div v-if="data" class="grid items-start gap-5 xl:grid-cols-2">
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

        <Section
          title="App time"
          :description="
            total
              ? `${span(total)} at your computer${hosts.length > 1 && !hosts.includes(host) ? 's' : ''}`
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
                <i class="size-3 rounded-sm" :style="{ background: GROUPS[g.group].colour }" />{{
                  GROUPS[g.group].name
                }}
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
                <div v-if="open === a.app" class="mt-3 grid gap-2">
                  <div
                    v-for="x in [
                      {
                        name: a.app,
                        seconds: a.seconds,
                        whole: true,
                        about: '',
                        now: '',
                        pages: [] as typeof a.titles,
                        channels: [] as { name: string; seconds: number }[],
                      },
                      ...(a.sites.length
                        ? a.sites.map(w => ({
                            name: w.name,
                            seconds: w.seconds,
                            whole: false,
                            about: '',
                            now: w.group,
                            pages: w.pages,
                            channels: w.channels,
                          }))
                        : a.titles.map(t => ({
                            name: t.name,
                            seconds: t.seconds,
                            whole: false,
                            about: t.about,
                            now: groupOf(t.one, rules),
                            pages: [] as typeof a.titles,
                            channels: [] as { name: string; seconds: number }[],
                          }))),
                    ]"
                    :key="x.name + x.whole"
                    class="grid grid-cols-[1fr_auto] items-start gap-x-3 gap-y-1 text-sm"
                  >
                    <span class="min-w-0 self-center wrap-anywhere"
                      >{{ x.whole ? `All of ${a.name}` : x.name }}
                      <span class="text-muted-foreground"
                        >{{ span(x.seconds) }}<template v-if="x.about">, {{ x.about }}</template></span
                      ></span
                    >
                    <NativeSelect
                      :model-value="ruleOf(x.name, x.whole)?.group || ''"
                      :aria-label="`What ${x.whole ? a.name : x.name} is for`"
                      class="h-9 py-0 text-sm"
                      @update:model-value="setGroup(x.name, x.whole, String($event || ''))"
                      ><option value="">{{ x.whole ? 'Automatic' : GROUPS[x.now].name }}</option>
                      <option v-for="(g, k) in GROUPS" :key="k" :value="k">{{ g.name }}</option></NativeSelect
                    >
                    <p v-if="x.channels.length > 1" class="col-span-2 text-muted-foreground wrap-anywhere">
                      Channels: {{ inside(x.channels) }}
                    </p>
                    <ul v-if="x.pages.length" class="col-span-2 mb-1 grid gap-1 border-l-2 pl-3 text-muted-foreground">
                      <li v-for="t in x.pages" :key="t.name" class="wrap-anywhere">
                        <span class="text-foreground">{{ t.name }}</span> {{ span(t.seconds)
                        }}<template v-if="t.channel">, by {{ t.channel }}</template
                        ><template v-if="t.about">, {{ t.about }}</template>
                      </li>
                    </ul>
                  </div>
                  <form
                    class="grid gap-1.5"
                    @submit.prevent="rename(a.app, ($event.target as HTMLFormElement).shown.value)"
                  >
                    <label :for="'shown-' + a.app" class="text-sm"
                      >Name shown
                      <span v-if="[...a.raw].join() !== a.name" class="text-muted-foreground wrap-anywhere"
                        >({{ [...a.raw].join(', ') }})</span
                      ></label
                    >
                    <div class="flex gap-2">
                      <Input
                        :id="'shown-' + a.app"
                        :key="a.name"
                        name="shown"
                        :default-value="a.name"
                        :placeholder="a.app"
                        maxlength="60"
                        autocomplete="off"
                      /><Button type="submit" variant="secondary">Save</Button>
                    </div>
                  </form>
                  <p v-if="!a.titles.length" class="text-sm text-muted-foreground">
                    This computer does not send window names. Turn that on under App time.
                  </p>
                </div>
              </div>
            </div>
            <Button v-if="list.length > 10" variant="ghost" size="sm" class="mt-1" @click="more = !more">{{
              more ? 'Show less' : `Show ${list.length - 10} more`
            }}</Button>
          </template>
        </Section>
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
