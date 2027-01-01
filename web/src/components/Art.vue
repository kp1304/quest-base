<script setup lang="ts">
// Any picture in the app, by name. It follows the theme.
import { computed } from 'vue'
import { drawing } from '@/lib/art'
import { dark } from '@/lib/ui'

const props = withDefaults(defineProps<{ name: string; count?: number; level?: number }>(), { count: 1, level: 100 })
const art = computed(() => drawing(props.name, dark.value, props.count, props.level))
</script>

<template>
  <!-- eslint-disable-next-line vue/no-v-html : drawn by lib/art.js from fixed names and numbers, never from what people type -->
  <svg
    :class="dark ? 'line-art' : ''"
    :viewBox="`0 0 ${art.w} ${art.h}`"
    :shape-rendering="dark ? undefined : 'crispEdges'"
    aria-hidden="true"
    v-html="art.html"
  />
</template>
