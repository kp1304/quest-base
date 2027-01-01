<script setup lang="ts">
// A month of your days. The bar in each day is that day from midnight to midnight, coloured by what
// each hour was mostly used for, and fuller the more of the hour was spent at the computer.
import { ChevronLeft, ChevronRight, MapPin } from '@lucide/vue'
import { computed } from 'vue'
import { Button } from '@/components/ui/button'
import type { Cell } from '@/lib/day'
import { KINDS, moveMonth, span } from '@/lib/day'

const props = defineProps<{ days: Cell[]; first: string; last: string }>()
const day = defineModel<string>('day', { required: true })
const month = defineModel<string>('month', { required: true })
const title = computed(() =>
  new Date(`${month.value}-01T12:00`).toLocaleDateString('en', { month: 'long', year: 'numeric' }),
)
const blanks = computed(() => (new Date(`${month.value}-01T12:00`).getDay() + 6) % 7) // weeks start on Monday
const bar = (c: Cell) =>
  c.hours.length
    ? `linear-gradient(to right, ${c.hours.map((h, i) => `${h ? `color-mix(in oklab, ${KINDS[h.kind].colour} ${Math.round(30 + (h.seconds / 3600) * 70)}%, var(--muted))` : 'var(--muted)'} ${i / 0.24}% ${(i + 1) / 0.24}%`).join(', ')})`
    : 'var(--muted)'
const short = (s: number) => (s < 3600 ? span(s) : `${Math.round(s / 3600)} h`)
const label = (c: Cell) =>
  `${c.day}, ${c.seconds ? `${span(c.seconds)} at the computer` : 'no app time'}${c.out ? ', places reported' : ''}`
</script>

<template>
  <div class="grid gap-2">
    <div class="flex items-center gap-2">
      <Button
        variant="secondary"
        size="icon"
        aria-label="Month before"
        :disabled="!!first && month <= first.slice(0, 7)"
        @click="month = moveMonth(month, -1)"
        ><ChevronLeft
      /></Button>
      <h3 class="flex-1 text-center font-bold" aria-live="polite">{{ title }}</h3>
      <Button
        variant="secondary"
        size="icon"
        aria-label="Month after"
        :disabled="month >= last.slice(0, 7)"
        @click="month = moveMonth(month, 1)"
        ><ChevronRight
      /></Button>
    </div>
    <div class="grid grid-cols-7 gap-1">
      <span
        v-for="d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']"
        :key="d"
        class="text-center text-xs text-muted-foreground"
        aria-hidden="true"
        >{{ d }}</span
      >
      <span v-for="n in blanks" :key="'b' + n" />
      <button
        v-for="c in days"
        :key="c.day"
        type="button"
        :disabled="c.day > last"
        :aria-pressed="c.day === day"
        :aria-label="label(c)"
        :title="label(c)"
        class="grid h-16 min-w-0 content-between rounded-md border p-1 text-left outline-none hover:bg-accent/40 focus-visible:ring-3 focus-visible:ring-ring/50 disabled:pointer-events-none disabled:opacity-40 aria-pressed:border-primary aria-pressed:bg-accent"
        @click="day = c.day"
      >
        <span class="flex items-center justify-between text-sm leading-none"
          ><span :class="(c.day === day || c.day === last) && 'font-bold'">{{ +c.day.slice(8) }}</span
          ><MapPin v-if="c.out" class="size-3 text-muted-foreground"
        /></span>
        <span class="text-xs leading-none whitespace-nowrap text-muted-foreground">{{
          c.seconds ? short(c.seconds) : ''
        }}</span>
        <i class="block h-2 rounded-[2px]" :class="!c.hours.length && 'opacity-40'" :style="{ background: bar(c) }" />
      </button>
    </div>
    <p class="text-sm text-muted-foreground">
      Each bar runs from midnight to midnight. <MapPin class="inline size-3.5" aria-hidden="true" /> means a phone
      reported a place.
    </p>
  </div>
</template>
