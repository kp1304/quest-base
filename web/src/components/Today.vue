<script setup lang="ts">
// The middle of the dashboard. The most urgent part comes first: on top on a phone, top left on a computer.
// The third part goes below the shorter of the first two.
import { computed, ref, watch } from 'vue'
import NeedsYou from '@/components/NeedsYou.vue'
import NewsTop from '@/components/NewsTop.vue'
import QuestsTop from '@/components/QuestsTop.vue'
import { isFolded } from '@/lib/folds'
import { isDone } from '@/lib/model'
import { area } from '@/lib/route'
import { isHere, quests } from '@/lib/store'
import { needGroups, needsRank, newsRank, questsRank } from '@/lib/urgent'

const news = ref({ count: 0, danger: false })
watch(area, () => { news.value = { count: 0, danger: false } }, { flush: 'sync' })
// `size` is about how many rows it shows, to know which of two parts is shorter.
const rowsOf = (id: string, n: number) => isFolded(id) ? 1 : n
const parts = computed(() => [
  { id: 'needs', is: NeedsYou, rank: needsRank.value, size: rowsOf('needs', 2 + needGroups.value.reduce((n, g) => n + 1 + rowsOf(`needs-${g.id}`, g.list.length), 0)) },
  { id: 'quests', is: QuestsTop, rank: questsRank.value, size: rowsOf('quests', 5 + Math.min(12, quests.value.filter(q => isHere(q) && !isDone(q)).length)) },
  { id: 'news', is: NewsTop, rank: news.value.count ? newsRank(news.value.danger) : 9, size: rowsOf('news', 1 + news.value.count) },
].sort((a, b) => a.rank - b.rank))
const PLACE = ['', '@4xl:col-start-2 @4xl:row-start-1', '']
const place = (i: number) => {
  const firstIsShorter = parts.value[0].size < parts.value[1].size
  return i === 2 ? (firstIsShorter ? '@4xl:col-start-1 @4xl:row-start-2' : '@4xl:col-start-2 @4xl:row-start-2') : [PLACE[i], (i === 0) !== firstIsShorter && '@4xl:row-span-2']
}
const found = (count: number, danger: boolean) => { news.value = { count, danger } }
</script>

<template>
  <div class="@container min-w-0">
    <div class="grid items-start gap-5 @4xl:grid-cols-2 @4xl:grid-rows-[auto_1fr]">
      <component :is="p.is" v-for="(p, i) in parts" :key="p.id === 'news' ? `news-${area}` : p.id" class="min-w-0" :class="place(i)" v-on="p.id === 'news' ? { found } : {}" />
    </div>
  </div>
</template>
