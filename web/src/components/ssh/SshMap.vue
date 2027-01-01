<script setup lang="ts">
// The map of who can log in where, on the SSH keys page. It only shows what the devices said in their last
// scan. lib/sshmap.ts works out the dots and lines, SshGraph draws them.
import { computed, ref, watch } from 'vue'
import Section from '@/components/Section.vue'
import SshDot from '@/components/ssh/SshDot.vue'
import SshGraph from '@/components/ssh/SshGraph.vue'
import { AREAS } from '@/lib/model'
import { area } from '@/lib/route'
import { sshMap } from '@/lib/sshmap'
import { app, gear, isHere, keys } from '@/lib/store'

const map = computed(() => sshMap(gear.value, keys.value, isHere))
const chosen = ref('')
const dot = computed(() => map.value.dots.find(d => d.id === chosen.value))
watch(area, () => (chosen.value = ''))
const summary = computed(() => {
  const n = map.value.lines.length
  return `${map.value.dots.length} places, ${n} connection${n === 1 ? '' : 's'}`
})
const LEGEND = [
  ['key', 'Its key may log in there'],
  ['ticked', 'Ticked here, its key was not seen there'],
  ['been', 'Has connected before, or is set up to'],
  ['away', 'Fades out: outside your home'],
]
</script>

<template>
  <Section v-if="map.dots.length > 1" title="Who can log in where" fold="ssh-map" :summary="summary">
    <div class="grid gap-4 px-2 lg:grid-cols-[minmax(0,1fr)_19rem]">
      <SshGraph
        v-model="chosen"
        :dots="map.dots"
        :lines="map.lines"
        :name="`quest-ssh-map-${area}`"
        label="Map of SSH connections. Press a dot to read its connections, or move it with the arrow keys."
      />
      <SshDot v-if="dot" :dot="dot" :map="map" @choose="chosen = $event" />
      <div v-else class="grid content-start gap-3 text-sm">
        <p>An arrow goes from the device that logs in to the one it gets into. Press a dot for the details.</p>
        <ul class="grid gap-2">
          <li v-for="[how, text] in LEGEND" :key="how" class="flex items-center gap-3">
            <span
              class="w-10 shrink-0"
              :class="{
                'border-t-3 border-success': how === 'key',
                'border-t-2 border-dashed border-warning': how === 'ticked',
                'border-t-2 border-muted-foreground': how === 'been',
                'h-0.5 bg-linear-to-r from-muted-foreground to-transparent': how === 'away',
              }"
              aria-hidden="true"
            />{{ text }}
          </li>
        </ul>
        <p class="text-muted-foreground">
          Drag a dot to move it, and it stays there. Drag the background to look around. Press the map once, and the
          wheel zooms.
        </p>
        <p v-if="map.silent.length && app.mode === 'server'" class="text-muted-foreground">
          Not read yet: {{ map.silent.join(', ') }}. Press Scan now on its page in Gear. That needs a connected
          computer, or a phone that scans through Termux.
        </p>
        <p v-if="map.elsewhere" class="text-muted-foreground">
          {{ map.elsewhere }} more {{ map.elsewhere > 1 ? 'connections go' : 'connection goes' }} to or from
          {{ AREAS[area === 'work' ? 'personal' : 'work'] }}.
        </p>
      </div>
    </div>
  </Section>
</template>
