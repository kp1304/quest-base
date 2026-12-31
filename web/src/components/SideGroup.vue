<script setup lang="ts">
// One half of the dashboard: the main quest, what needs attention, and the other quests of one side.
import { computed } from 'vue'
import ItemRow from '@/components/ItemRow.vue'
import QuestCard from '@/components/QuestCard.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { isDone, LINES } from '@/lib/model'
import type { Page } from '@/lib/route'
import { goTo } from '@/lib/route'
import { coming, quests, services, sideOf } from '@/lib/store'
import { setArea } from '@/lib/ui'

const props = defineProps<{ side: string }>()
const mine = (x: any) => sideOf(x) === props.side
const line = (k: string) => quests.value.filter(q => q.line === k && !isDone(q) && mine(q))
const main = computed(() => line('main')[0])
const soon = computed(() => coming.value.filter(mine)), down = computed(() => services.value.filter(s => s.state === 'stopped' && mine(s)))
const lines = computed(() => Object.entries(LINES).map(([k, name]) => ({ k, name: k === 'main' ? 'Next main quests' : name + 's', all: line(k), list: k === 'main' ? line(k).slice(1) : line(k) })).filter(l => l.list.length))
const go = (p: Page, filter = 'all') => { if (['personal', 'work'].includes(props.side)) setArea(props.side); goTo(p, filter) }
const SHOW = 4
</script>

<template>
  <div class="@container grid min-w-0 content-start gap-5">
    <div class="grid gap-5" :class="main && '@4xl:grid-cols-[2fr_1fr]'">
      <QuestCard v-if="main" :quest="main" />
      <Section title="Needs attention">
        <template #action><Button variant="ghost" size="sm" @click="go('upkeep')">All upkeep</Button></template>
        <div v-if="soon.length || down.length" class="divided"><ItemRow v-for="x in [...soon.slice(0, 5), ...down.slice(0, 3)]" :key="x.id" :item="x" /></div>
        <p v-else class="px-2 py-3 text-muted-foreground">Nothing due in the next 30 days.</p>
      </Section>
    </div>
    <div v-if="lines.length" class="grid gap-5 @3xl:grid-cols-[repeat(auto-fit,minmax(18rem,1fr))]">
      <Section v-for="l in lines" :key="l.k" :title="l.name">
        <template #action><Button variant="ghost" size="sm" @click="go('quests', l.k)">{{ l.all.length > SHOW ? `All ${l.all.length}` : 'Open list' }}</Button></template>
        <div class="divided"><ItemRow v-for="x in l.list.slice(0, SHOW)" :key="x.id" :item="x" hide-line /></div>
      </Section>
    </div>
  </div>
</template>
