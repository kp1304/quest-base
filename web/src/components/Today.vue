<script setup lang="ts">
// The parts of the dashboard. The most urgent one comes first: on top on a phone, top left on a computer.
// On a computer, each next part goes below the shorter column. Then come the shelves, and last what is empty.
import { useResizeObserver } from '@vueuse/core'
import { computed, onMounted, onUnmounted, reactive, ref, watch } from 'vue'
import CalendarTop from '@/components/CalendarTop.vue'
import NeedsYou from '@/components/NeedsYou.vue'
import NewsTop from '@/components/NewsTop.vue'
import QuestsTop from '@/components/QuestsTop.vue'
import { hasCalendar, loadCalendar, shown as calendarRows } from '@/lib/calendar'
import { isFolded } from '@/lib/folds'
import { isDone } from '@/lib/model'
import { area } from '@/lib/route'
import { isHere, quests } from '@/lib/store'
import { calendarRank, needGroups, needsRank, newsRank, NOTHING, questsRank } from '@/lib/urgent'

const news = ref({ count: 0, danger: false })
watch(
  area,
  () => {
    news.value = { count: 0, danger: false }
  },
  { flush: 'sync' },
)
// Also when you come back to a page that was open for long.
const fresh = () => {
  if (!document.hidden) loadCalendar()
}
let timer = 0
onMounted(() => {
  loadCalendar()
  timer = window.setInterval(fresh, 300000)
  document.addEventListener('visibilitychange', fresh)
})
onUnmounted(() => {
  clearInterval(timer)
  document.removeEventListener('visibilitychange', fresh)
})
watch(area, loadCalendar)
// `size` is about how many rows it shows, to know which of two parts is shorter.
const rowsOf = (id: string, n: number) => (isFolded(id) ? 1 : n)
const parts = computed(() =>
  [
    {
      id: 'needs',
      is: NeedsYou,
      rank: needsRank.value,
      size: rowsOf('needs', 2 + needGroups.value.reduce((n, g) => n + 1 + rowsOf(`needs-${g.id}`, g.list.length), 0)),
    },
    {
      id: 'quests',
      is: QuestsTop,
      rank: questsRank.value,
      size: rowsOf('quests', 5 + Math.min(12, quests.value.filter(q => isHere(q) && !isDone(q)).length)),
    },
    ...(hasCalendar.value
      ? [
          {
            id: 'calendar',
            is: CalendarTop,
            rank: calendarRank.value,
            size: rowsOf('calendar', 7 + Math.min(10, calendarRows.value.length)),
          },
        ]
      : []),
    {
      id: 'news',
      is: NewsTop,
      rank: news.value.count ? newsRank(news.value.danger) : NOTHING,
      size: rowsOf('news', 1 + news.value.count),
    },
  ].sort((a, b) => a.rank - b.rank),
)
const filled = computed(() => parts.value.filter(p => p.rank < NOTHING))
const empty = computed(() => parts.value.filter(p => p.rank >= NOTHING && p.id !== 'news'))
// News shows nothing by itself when there is none. It stays in the first group, because it is what looks for some.
const shown = computed(() =>
  news.value.count ? filled.value : [...filled.value, ...parts.value.filter(p => p.id === 'news')],
)
/* Two columns on a computer. Every part takes as many small rows as it is high, so parts of different heights fit under each other. */
const ROW = 4
const GAP = 20
const second = computed(() => {
  const sums = [0, 0]
  const out = new Set<string>()
  filled.value.forEach((p, i) => {
    const c = i < 2 ? i : sums[0] < sums[1] ? 0 : 1
    sums[c] += p.size
    if (c) out.add(p.id)
  })
  return out
})
const boxes = ref<HTMLElement[]>([])
const rows = reactive<Record<string, number>>({})
useResizeObserver(boxes, l => {
  for (const e of l) {
    const el = e.target as HTMLElement
    rows[el.dataset.part!] = Math.ceil((el.offsetHeight + GAP) / ROW)
  }
})
const found = (count: number, danger: boolean) => {
  news.value = { count, danger }
}
</script>

<template>
  <div class="@container grid min-w-0 gap-5">
    <div
      class="grid items-start gap-5 @4xl:-mb-5 @4xl:auto-rows-[4px] @4xl:grid-cols-2 @4xl:gap-y-0"
      :class="!filled.length && 'hidden'"
    >
      <div
        v-for="p in shown"
        :key="p.id"
        ref="boxes"
        :data-part="p.id"
        :style="{ '--rows': rows[p.id] || 1 }"
        class="min-w-0 @4xl:[grid-row-end:span_var(--rows)]"
        :class="[
          p.rank >= NOTHING && 'hidden',
          filled.length < 2 ? '@4xl:col-span-2' : second.has(p.id) ? '@4xl:col-start-2' : '@4xl:col-start-1',
        ]"
      >
        <component :is="p.is" :key="p.id === 'news' ? area : p.id" v-on="p.id === 'news' ? { found } : {}" />
      </div>
    </div>
    <slot />
    <div v-if="empty.length" class="grid items-start gap-5" :class="empty.length > 1 && '@4xl:grid-cols-2'">
      <component :is="p.is" v-for="p in empty" :key="p.id" class="min-w-0" />
    </div>
  </div>
</template>
