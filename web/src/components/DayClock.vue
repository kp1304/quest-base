<script setup lang="ts">
// 24 hours as a clock: midnight at the top, noon at the bottom. Each step is a quarter of an hour,
// coloured by what it was mostly used for, and longer the more of it was spent at the computer.
import { computed, ref } from 'vue'
import type { Quarter } from '@/lib/day'
import { clockTime, KINDS, span } from '@/lib/day'

const props = defineProps<{
  quarters: (Quarter | null)[]
  total: number
  places: { from: number; to: number; name: string }[]
  now: number | null
}>()
const at = ref<number | null>(null)
const box = ref<SVGSVGElement>()
const IN = 84
const OUT = 132
const point = (r: number, slot: number) => {
  const a = (slot / 96) * 2 * Math.PI - Math.PI / 2
  return `${(160 + r * Math.cos(a)).toFixed(2)} ${(160 + r * Math.sin(a)).toFixed(2)}`
}
const arc = (from: number, to: number, r1: number, r2: number) => {
  const big = to - from > 48 ? 1 : 0
  return `M${point(r1, from)} A${r1} ${r1} 0 ${big} 1 ${point(r1, to)} L${point(r2, to)} A${r2} ${r2} 0 ${big} 0 ${point(r2, from)}Z`
}
const steps = computed(() =>
  props.quarters
    .map(
      (q, i) =>
        q && {
          i,
          d: arc(i + 0.08, i + 0.92, IN, IN + (OUT - IN) * (0.3 + (0.7 * q.seconds) / 900)),
          colour: KINDS[q.kind].colour,
        },
    )
    .filter(x => !!x),
)
const stays = computed(() =>
  props.places
    .filter(p => p.to - p.from > 0.3)
    .map((p, i) => ({ ...p, i, d: arc(p.from + 0.15, Math.min(96, p.to) - 0.15, 72, 78) })),
)
const q = computed(() => (at.value === null ? null : props.quarters[at.value]))
const place = computed(() =>
  at.value === null ? '' : props.places.find(p => at.value! + 0.5 >= p.from && at.value! + 0.5 < p.to)?.name || '',
)
const read = computed(() =>
  at.value === null
    ? ''
    : `${clockTime(at.value)}, ${q.value ? `${KINDS[q.value.kind].name}, ${q.value.apps[0][0]}` : 'not at the computer'}${place.value ? `, ${place.value}` : ''}`,
)
const cut = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1) + '…' : s)
const move = (e: PointerEvent) => {
  const b = box.value!.getBoundingClientRect()
  const x = e.clientX - b.left - b.width / 2
  const y = e.clientY - b.top - b.height / 2
  at.value =
    Math.hypot(x, y) < b.width * 0.12
      ? null
      : Math.floor((((Math.atan2(y, x) + Math.PI / 2 + 2 * Math.PI) % (2 * Math.PI)) / (2 * Math.PI)) * 96) % 96
}
const key = (e: KeyboardEvent) => {
  const step = (
    { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 4, PageDown: -4 } as Record<string, number>
  )[e.key]
  if (step) at.value = ((at.value ?? props.quarters.findIndex(Boolean) - step) + step + 96) % 96
  else if (e.key === 'Home') at.value = 0
  else if (e.key === 'End') at.value = 95
  else return
  e.preventDefault()
}
</script>

<template>
  <svg
    ref="box"
    viewBox="0 0 320 320"
    class="mx-auto block w-full max-w-md touch-pan-y rounded-full outline-none select-none focus-visible:ring-3 focus-visible:ring-ring/50"
    role="slider"
    tabindex="0"
    aria-label="24 hours. Use the arrow keys to read each quarter of an hour"
    aria-valuemin="0"
    aria-valuemax="95"
    :aria-valuenow="at ?? 0"
    :aria-valuetext="read || `${span(total)} at the computer`"
    @pointermove="move"
    @pointerdown="move"
    @pointerleave="$event.pointerType === 'mouse' && (at = null)"
    @keydown="key"
    @blur="at = null"
  >
    <circle cx="160" cy="160" :r="(IN + OUT) / 2" fill="none" stroke="var(--muted)" :stroke-width="OUT - IN" />
    <path v-for="s in stays" :key="'p' + s.i" :d="s.d" fill="var(--muted-foreground)" :opacity="s.i % 2 ? 0.45 : 0.8" />
    <path
      v-for="s in steps"
      :key="s.i"
      :d="s.d"
      :style="{ fill: s.colour }"
      :opacity="at === null || at === s.i ? 1 : 0.55"
    />
    <path
      v-if="at !== null"
      :d="arc(at, at + 1, IN - 2, OUT + 2)"
      fill="none"
      stroke="var(--foreground)"
      stroke-width="1.5"
    />
    <line
      v-if="now !== null"
      :x1="point(IN - 4, now).split(' ')[0]"
      :y1="point(IN - 4, now).split(' ')[1]"
      :x2="point(OUT + 6, now).split(' ')[0]"
      :y2="point(OUT + 6, now).split(' ')[1]"
      stroke="var(--foreground)"
      stroke-width="2"
      stroke-linecap="round"
    />
    <text
      v-for="h in 8"
      :key="h"
      :x="point(147, (h - 1) * 12).split(' ')[0]"
      :y="point(147, (h - 1) * 12).split(' ')[1]"
      text-anchor="middle"
      dominant-baseline="central"
      fill="var(--muted-foreground)"
      font-size="12"
    >
      {{ String((h - 1) * 3).padStart(2, '0') }}
    </text>
    <g text-anchor="middle" fill="var(--foreground)" aria-hidden="true">
      <template v-if="at === null">
        <text x="160" y="156" font-size="24" font-weight="700">{{ span(total) }}</text>
        <text x="160" y="177" font-size="12" fill="var(--muted-foreground)">at the computer</text>
      </template>
      <template v-else>
        <text x="160" y="142" font-size="20" font-weight="700">{{ clockTime(at) }}</text>
        <text x="160" y="162" font-size="12">{{ q ? KINDS[q.kind].name : 'Away' }}</text>
        <text x="160" y="179" font-size="12" fill="var(--muted-foreground)">{{ q ? cut(q.apps[0][0], 20) : '' }}</text>
        <text v-if="place" x="160" y="196" font-size="11" fill="var(--muted-foreground)">{{ cut(place, 18) }}</text>
      </template>
    </g>
  </svg>
</template>
