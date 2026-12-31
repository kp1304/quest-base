<script setup lang="ts">
// The middle of the dashboard: what needs you on the left, your quests on the right, and news below the shorter one.
// On a phone they come in that order: needs you, quests, news.
import { computed } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import ItemRow from '@/components/ItemRow.vue'
import NeedsYou from '@/components/NeedsYou.vue'
import NewsTop from '@/components/NewsTop.vue'
import QuestCard from '@/components/QuestCard.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { isDone, LINES } from '@/lib/model'
import { area, goTo } from '@/lib/route'
import { needy, stopped } from '@/lib/servers'
import { app, coming, isHere, quests } from '@/lib/store'

const line = (k: string) => quests.value.filter(q => q.line === k && !isDone(q) && isHere(q))
const main = computed(() => line('main')[0])
const SHOW = 4, ORDER = ['daily', 'main', 'side', 'hobby']
const lines = computed(() => ORDER.map(k => ({ k, name: k === 'main' ? 'Next main quests' : LINES[k] + 's', all: line(k), list: k === 'main' ? line(k).slice(1) : line(k) })).filter(l => l.list.length))
/** Much is waiting, so that column is the long one. */
const busy = computed(() => coming.value.length + needy.value.length + stopped.value.length + app.sick.length > 4)
</script>

<template>
  <div class="@container min-w-0">
    <div class="grid items-start gap-5 @4xl:grid-cols-2 @4xl:grid-rows-[auto_1fr]">
      <NeedsYou class="min-w-0" :class="busy && '@4xl:row-span-2'" />
      <div class="grid min-w-0 gap-5 @4xl:col-start-2 @4xl:row-start-1" :class="!busy && '@4xl:row-span-2'">
        <QuestCard v-if="main" :quest="main" />
        <Section v-if="lines.length || !main" title="Quests">
          <template #action><Button variant="ghost" size="sm" @click="goTo('quests')">All quests</Button></template>
          <div v-for="l in lines" :key="l.k" class="not-first:mt-4">
            <div class="flex min-h-9 items-center justify-between gap-2 pl-2"><h3 class="text-sm font-bold text-muted-foreground">{{ l.name }}</h3><Button variant="ghost" size="sm" :aria-label="`Open ${l.name.toLowerCase()}`" @click="goTo('quests', l.k)">{{ l.all.length > SHOW ? `All ${l.all.length}` : 'Open list' }}</Button></div>
            <div class="divided"><ItemRow v-for="x in l.list.slice(0, SHOW)" :key="x.id" :item="x" hide-line /></div>
          </div>
          <EmptyState v-if="!lines.length" art="quest" :title="quests.some(isHere) ? 'No open quests' : 'No quests yet'" text="Pick the one big thing you want to finish, and give it a few steps." />
        </Section>
      </div>
      <NewsTop :key="area" class="min-w-0" :class="busy && '@4xl:col-start-2'" />
    </div>
  </div>
</template>
