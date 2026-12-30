<script setup lang="ts">
// A labelled shelf with gear standing on it. Pink or yellow dots mean a reminder is due.
import type { Row } from '@/lib/model'
import Art from '@/components/Art.vue'
import { when } from '@/lib/model'
import { openItem } from '@/lib/route'
import { lampOf, upkeep } from '@/lib/store'

defineProps<{ title: string, items: Row[] }>()
const TEXT = { late: 'overdue', soon: 'due within 30 days', ask: 'needs a date', ok: '' }
const due = (id: string) => { const l = lampOf(id); return l === 'late' || l === 'soon' ? when(upkeep.value.find(u => u.asset === id && u.due)!.due) : '' }
</script>

<template>
  <section class="rounded-xl bg-card p-3 pb-4" :style="{ flexGrow: items.length, flexBasis: Math.min(items.length, 3) * 7 + 'rem' }">
    <h2 class="px-1 text-sm">{{ title }}</h2>
    <div class="grid sm:grid-cols-[repeat(auto-fit,minmax(5.8rem,1fr))] grid-cols-[repeat(auto-fit,minmax(5.5rem,1fr))] gap-y-4">
      <button v-for="g in items" :key="g.id" type="button" class="group/thing relative grid content-start justify-items-center rounded-md text-center outline-none focus-visible:ring-3 focus-visible:ring-ring" @click="openItem(g.id)">
        <span class="grid w-full justify-items-center border-b-3 border-shelf pt-3"><Art :name="g.kind" class="h-16 w-21 transition-transform group-hover/thing:-translate-y-0.5" /></span>
        <i v-if="lampOf(g.id) !== 'ok'" class="absolute top-1 left-[calc(50%+2.4rem)] size-2.5 rounded-full" :class="lampOf(g.id) === 'late' ? 'bg-destructive' : lampOf(g.id) === 'soon' ? 'bg-[#ff4d9d]' : 'bg-[#ffe14d] ring-1 ring-black/40'" />
        <span class="px-1 pt-1.5 text-xs leading-tight wrap-anywhere sm:text-sm">{{ g.name }}<b v-if="due(g.id)" class="block text-warning">{{ due(g.id) }}</b><span v-else-if="lampOf(g.id) !== 'ok'" class="sr-only">, {{ TEXT[lampOf(g.id)] }}</span></span>
      </button>
    </div>
  </section>
</template>
