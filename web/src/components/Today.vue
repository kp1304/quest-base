<script setup lang="ts">
// The parts of the dashboard. The most urgent one comes first: on top on a phone, top left on a computer.
// The third part goes below the shorter of the first two. Then come the shelves, and last what is empty.
import { computed, ref, watch } from 'vue'
import NeedsYou from '@/components/NeedsYou.vue'
import NewsTop from '@/components/NewsTop.vue'
import QuestsTop from '@/components/QuestsTop.vue'
import { isFolded } from '@/lib/folds'
import { isDone } from '@/lib/model'
import { area } from '@/lib/route'
import { isHere, quests } from '@/lib/store'
import { needGroups, needsRank, newsRank, NOTHING, questsRank } from '@/lib/urgent'

const news = ref({ count: 0, danger: false })
watch(area, () => { news.value = { count: 0, danger: false } }, { flush: 'sync' })
// `size` is about how many rows it shows, to know which of two parts is shorter.
const rowsOf = (id: string, n: number) => isFolded(id) ? 1 : n
const parts = computed(() => [
  { id: 'needs', is: NeedsYou, rank: needsRank.value, size: rowsOf('needs', 2 + needGroups.value.reduce((n, g) => n + 1 + rowsOf(`needs-${g.id}`, g.list.length), 0)) },
  { id: 'quests', is: QuestsTop, rank: questsRank.value, size: rowsOf('quests', 5 + Math.min(12, quests.value.filter(q => isHere(q) && !isDone(q)).length)) },
  { id: 'news', is: NewsTop, rank: news.value.count ? newsRank(news.value.danger) : NOTHING, size: rowsOf('news', 1 + news.value.count) },
].sort((a, b) => a.rank - b.rank))
const filled = computed(() => parts.value.filter(p => p.rank < NOTHING)), empty = computed(() => parts.value.filter(p => p.rank >= NOTHING && p.id !== 'news'))
// News shows nothing by itself when there is none. It stays in the first group, because it is what looks for some.
const shown = computed(() => news.value.count ? filled.value : [...filled.value, ...parts.value.filter(p => p.id === 'news')])
const PLACE = ['', '@4xl:col-start-2 @4xl:row-start-1', '']
const place = (i: number) => {
  if (filled.value.length < 2) return '@4xl:col-span-2'
  const firstIsShorter = filled.value[0].size < filled.value[1].size
  return i === 2 ? (firstIsShorter ? '@4xl:col-start-1 @4xl:row-start-2' : '@4xl:col-start-2 @4xl:row-start-2') : [PLACE[i], (i === 0) !== firstIsShorter && '@4xl:row-span-2']
}
const found = (count: number, danger: boolean) => { news.value = { count, danger } }
</script>

<template>
  <div class="@container grid min-w-0 gap-5">
    <div class="grid items-start gap-5 @4xl:grid-cols-2 @4xl:grid-rows-[auto_1fr]" :class="!filled.length && 'hidden'">
      <component :is="p.is" v-for="(p, i) in shown" :key="p.id === 'news' ? `news-${area}` : p.id" class="min-w-0" :class="place(i)" v-on="p.id === 'news' ? { found } : {}" />
    </div>
    <slot />
    <div v-if="empty.length" class="grid items-start gap-5" :class="empty.length > 1 && '@4xl:grid-cols-2'"><component :is="p.is" v-for="p in empty" :key="p.id" class="min-w-0" /></div>
  </div>
</template>
