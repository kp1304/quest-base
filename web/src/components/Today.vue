<script setup lang="ts">
// The dashboard below the shelves: the main quest, what needs attention, and the other quests.
import { computed } from 'vue'
import NewsTop from '@/components/NewsTop.vue'
import NeedRow from '@/components/NeedRow.vue'
import ItemRow from '@/components/ItemRow.vue'
import QuestCard from '@/components/QuestCard.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { isDone, LINES } from '@/lib/model'
import { area, goTo } from '@/lib/route'
import { needy, stopped } from '@/lib/servers'
import { coming, isHere, quests } from '@/lib/store'

const line = (k: string) => quests.value.filter(q => q.line === k && !isDone(q) && isHere(q))
const main = computed(() => line('main')[0])
// What runs out or has stopped is shown here from both sides, so you never miss it.
const soon = coming, down = stopped, weak = needy
const lines = computed(() => Object.entries(LINES).map(([k, name]) => ({ k, name: k === 'main' ? 'Next main quests' : name + 's', all: line(k), list: k === 'main' ? line(k).slice(1) : line(k) })).filter(l => l.list.length))
const SHOW = 4
</script>

<template>
  <div class="@container grid min-w-0 content-start gap-5">
    <div class="grid gap-5" :class="main && '@4xl:grid-cols-[2fr_1fr]'">
      <QuestCard v-if="main" :quest="main" />
      <Section title="Needs attention">
        <template #action><Button variant="ghost" size="sm" @click="goTo('upkeep')">All upkeep</Button></template>
        <div v-if="soon.length || down.length || weak.length" class="divided"><NeedRow v-for="g in weak.slice(0, 3)" :key="g.id" :item="g" show-side /><ItemRow v-for="x in [...soon.slice(0, 7), ...down.slice(0, 3)]" :key="x.id" :item="x" show-side /></div>
        <p v-else class="px-2 py-3 text-muted-foreground">Nothing due in the next 30 days, on either side.</p>
      </Section>
    </div>
    <div v-if="lines.length" class="grid gap-5 @3xl:grid-cols-[repeat(auto-fit,minmax(18rem,1fr))]">
      <Section v-for="l in lines" :key="l.k" :title="l.name">
        <template #action><Button variant="ghost" size="sm" @click="goTo('quests', l.k)">{{ l.all.length > SHOW ? `All ${l.all.length}` : 'Open list' }}</Button></template>
        <div class="divided"><ItemRow v-for="x in l.list.slice(0, SHOW)" :key="x.id" :item="x" hide-line /></div>
      </Section>
    </div>
    <NewsTop :key="area" />
  </div>
</template>
