<script setup lang="ts">
// What is behind the shelves on the dashboard. Every theme has its own view.
import { computed } from 'vue'
import { city } from '@/lib/art'
import { skin } from '@/lib/ui'

/* the same picture every time, from a small list of made-up numbers */
const roll = (n: number, k: number) => {
  const x = Math.sin(n * 91.7 + k * 47.3) * 9999
  return x - Math.floor(x)
}
const pine = (x: number, h: number) =>
  `M${x} ${400 - h}L${x + h * 0.2} ${400 - h * 0.62}H${x + h * 0.1}L${x + h * 0.27} ${400 - h * 0.3}H${x + h * 0.13}L${x + h * 0.33} 400H${x - h * 0.33}L${x - h * 0.13} ${400 - h * 0.3}H${x - h * 0.27}L${x - h * 0.1} ${400 - h * 0.62}H${x - h * 0.2}Z`
const pines = (seed: number, every: number, low: number, high: number) =>
  Array.from({ length: Math.ceil(3300 / every) }, (_, i) =>
    pine(i * every + roll(i, seed) * every * 0.7, low + roll(i, seed + 1) * (high - low)),
  ).join('')
const hills = (y: number, up: number, seed: number) => {
  let d = `M0 400V${y}`
  for (let x = 0; x < 3200; x += 400)
    d += `Q${x + 200} ${y - up * (0.4 + roll(x, seed))} ${x + 400} ${y + up * 0.2 * (roll(x, seed + 3) - 0.5)}`
  return d + 'V400Z'
}
const winter = computed(() => skin.value.startsWith('winter'))
const falls = computed(() => winter.value || skin.value === 'sakura')
const flakes = Array.from({ length: 34 }, (_, i) => ({
  left: roll(i, 1) * 100,
  size: 3 + roll(i, 2) * 5,
  time: 11 + roll(i, 3) * 14,
  wait: -roll(i, 4) * 25,
  sway: -20 + roll(i, 5) * 60,
}))
const LOOK: Record<string, [string, string, string]> = {
  'winter-night': ['#1b3553', '#dcebfb', '#0b1726'],
  'winter-morning': ['#a9c9e2', '#ffffff', '#4f7690'],
  forest: ['#1e3a2b', '#17301f', '#0c1a12'],
  sakura: ['#f7bccf', '#f3a5bf', '#e88aaa'],
}
const look = computed(() => LOOK[skin.value])
</script>

<template>
  <svg
    v-if="skin === 'neon'"
    class="absolute inset-x-0 top-0 h-52 w-full"
    viewBox="0 0 3200 400"
    preserveAspectRatio="xMidYMax slice"
    aria-hidden="true"
    v-html="city()"
  />
  <svg v-else-if="skin === 'batik'" class="absolute inset-0 size-full opacity-60" aria-hidden="true">
    <defs>
      <pattern id="parang" width="64" height="64" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
        <rect width="64" height="64" fill="#3a2414" />
        <path d="M0 8C20 8 20 40 40 40S60 56 64 56V64H0ZM24 0C44 0 44 24 64 24V0Z" fill="#8a5526" />
        <path d="M0 16C14 16 16 46 36 48S56 62 64 62" fill="none" stroke="#e0b070" stroke-width="2" />
        <circle cx="12" cy="44" r="3.5" fill="#24508a" />
        <circle cx="50" cy="12" r="3.5" fill="#24508a" />
      </pattern>
      <linearGradient id="fade" x2="0" y2="1">
        <stop offset="0" stop-color="#2a1b12" stop-opacity=".2" />
        <stop offset="1" stop-color="#2a1b12" stop-opacity=".85" />
      </linearGradient>
    </defs>
    <rect width="100%" height="100%" fill="url(#parang)" />
    <rect width="100%" height="100%" fill="url(#fade)" />
  </svg>
  <template v-else-if="look">
    <svg
      class="absolute inset-x-0 top-0 h-52 w-full"
      viewBox="0 0 3200 400"
      preserveAspectRatio="xMidYMax slice"
      aria-hidden="true"
    >
      <circle
        v-if="skin !== 'forest'"
        cx="2500"
        cy="110"
        r="46"
        :fill="skin === 'winter-night' ? '#f4f8ff' : skin === 'sakura' ? '#fff6f0' : '#fff7dc'"
      />
      <path :d="hills(260, 120, 1)" :fill="look[0]" />
      <template v-if="skin === 'sakura'">
        <path :d="hills(320, 70, 5)" :fill="look[1]" />
        <g
          v-for="i in 9"
          :key="i"
          :transform="`translate(${i * 350 - 200 + roll(i, 9) * 160} ${300 + roll(i, 8) * 20})`"
        >
          <path d="M-6 110C-2 50 -10 30 0 0C8 30 4 60 8 110Z" fill="#8a5a55" />
          <circle cx="-34" cy="0" r="40" :fill="look[2]" />
          <circle cx="34" cy="-4" r="44" :fill="look[2]" />
          <circle cy="-34" r="46" fill="#f2a2bd" />
        </g>
      </template>
      <template v-else>
        <path :d="pines(3, 110, 70, 150)" :fill="look[2]" opacity=".55" />
        <path :d="hills(350, 50, 7)" :fill="look[1]" />
        <path :d="pines(11, 230, 90, 190)" :fill="look[2]" />
      </template>
    </svg>
    <div v-if="falls" class="pointer-events-none absolute inset-x-0 top-0 h-52 overflow-hidden" aria-hidden="true">
      <i
        v-for="(f, i) in flakes"
        :key="i"
        class="drift absolute top-0"
        :class="winter ? 'rounded-full bg-white' : 'rounded-[80%_0] bg-[#e56b93]'"
        :style="{
          left: f.left + '%',
          width: f.size + 'px',
          height: f.size + 'px',
          '--time': f.time + 's',
          '--wait': f.wait + 's',
          '--sway': f.sway + 'px',
        }"
      />
    </div>
  </template>
</template>
