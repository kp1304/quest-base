<script setup lang="ts">
// A few unread items on the dashboard: warnings about what you use first, then what fits you.
import { computed, onMounted, ref, watch } from 'vue'
import NewsRow from '@/components/NewsRow.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import type { News, NewsState } from '@/lib/news'
import { forYouIn, touches } from '@/lib/news'
import { goTo } from '@/lib/route'
import { app } from '@/lib/store'

const emit = defineEmits<{ found: [number, boolean] }>()
const state = ref<NewsState>()
onMounted(
  () =>
    app.mode === 'server' &&
    api({ op: 'news' }).then(
      s => {
        state.value = s
      },
      () => {},
    ),
)
const week = Date.now() / 1000 - 7 * 86400
const rank = (n: News) => (touches(n).danger ? 3 : n.score)
const forYou = computed(() => forYouIn(state.value))
const top = computed(() =>
  (state.value?.items || [])
    .filter(n => !n.read && n.at > week && forYou.value(n))
    .sort((a, b) => rank(b) - rank(a) || b.at - a.at)
    .slice(0, 4),
)
// The dashboard puts news higher when there is a warning in it.
watch(top, l =>
  emit(
    'found',
    l.length,
    l.some(n => touches(n).danger),
  ),
)
const site = (n: News) => state.value!.feeds.find(f => f.id === n.feed)?.name || ''
const read = (n: News) => {
  n.read = 1
  api({ op: 'news_read', id: n.id, on: true }).catch(() => {})
}
</script>

<template>
  <Section v-if="top.length" title="News for you" fold="news" :summary="`${top.length} for you`">
    <template #action><Button variant="ghost" size="sm" @click="goTo('news')">All news</Button></template>
    <div class="divided"><NewsRow v-for="n in top" :key="n.id" :item="n" :site="site(n)" small @read="read(n)" /></div>
  </Section>
</template>
