<script setup lang="ts">
// Any picture in the app, by name. It follows the theme, and for devices and drives the icon style
// chosen in Settings. `drawn` keeps our own drawing, for the parts inside a computer.
import { computed } from 'vue'
import { drawing, fromSet } from '@/lib/art'
import { dark, iconStyle } from '@/lib/ui'

const props = withDefaults(
  defineProps<{ name: string; count?: number; level?: number; drawn?: boolean; look?: string }>(),
  { count: 1, level: 100, look: undefined },
)
const look = computed(() => (props.drawn ? '' : (props.look ?? iconStyle.value)))
const set = computed(() => fromSet(look.value, props.name))
const art = computed(() => set.value || drawing(props.name, dark.value, props.count, props.level))
</script>

<template>
  <!-- eslint-disable-next-line vue/no-v-html : drawn by lib/art.js from fixed names and numbers, never from what people type -->
  <svg
    :class="set ? `set-${look}` : dark ? 'line-art' : ''"
    :viewBox="`0 0 ${art.w} ${art.h}`"
    :shape-rendering="set || dark ? undefined : 'crispEdges'"
    aria-hidden="true"
    v-html="art.html"
  />
</template>
