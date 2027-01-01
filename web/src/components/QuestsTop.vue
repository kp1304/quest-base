<script setup lang="ts">
// Your quests on the dashboard: the main one, then the others by kind. Each kind has the first date on top.
import { computed } from 'vue'
import FoldButton from '@/components/FoldButton.vue'
import ItemRow from '@/components/ItemRow.vue'
import QuestCard from '@/components/QuestCard.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { isFolded } from '@/lib/folds'
import { isDone, LINES } from '@/lib/model'
import { goTo } from '@/lib/route'
import { isHere, quests } from '@/lib/store'
import { mainQuest, pressing } from '@/lib/urgent'

const open = computed(() => quests.value.filter(q => !isDone(q) && isHere(q)))
const SHOW = 4
const ORDER = ['daily', 'main', 'side', 'hobby']
const lines = computed(() =>
  ORDER.map(k => {
    const all = open.value.filter(q => q.line === k)
    return {
      k,
      name: k === 'main' ? 'Next main quests' : LINES[k] + 's',
      all,
      list: all.filter(q => q !== mainQuest.value && !pressing.value.includes(q)),
    }
  }).filter(l => l.list.length),
)
</script>

<template>
  <Section title="Quests" fold="quests" :summary="[`${open.length} open`, mainQuest?.name].filter(Boolean).join(', ')">
    <template #action><Button variant="ghost" size="sm" @click="goTo('quests')">All quests</Button></template>
    <QuestCard v-if="mainQuest" :quest="mainQuest" />
    <div v-for="l in lines" :key="l.k" class="not-first:mt-3">
      <div class="flex min-h-9 items-center justify-between gap-2 pl-2">
        <h3 class="text-sm font-bold text-muted-foreground">
          <FoldButton :id="`quests-${l.k}`">{{ l.name }} ({{ l.list.length }})</FoldButton>
        </h3>
        <Button variant="ghost" size="sm" :aria-label="`Open ${l.name.toLowerCase()}`" @click="goTo('quests', l.k)">{{
          l.list.length > SHOW ? `All ${l.all.length}` : 'Open list'
        }}</Button>
      </div>
      <div v-if="!isFolded(`quests-${l.k}`)" class="divided">
        <ItemRow v-for="x in l.list.slice(0, SHOW)" :key="x.id" :item="x" hide-line />
      </div>
    </div>
    <p v-if="!mainQuest && !lines.length" class="px-2 text-muted-foreground">
      {{
        open.length
          ? 'Your open quests are due soon, so they are under Needs you.'
          : quests.some(isHere)
            ? 'No open quests.'
            : 'No quests yet.'
      }}{{ open.length ? '' : ' Pick the one big thing you want to finish, and give it a few steps.' }}
    </p>
  </Section>
</template>
