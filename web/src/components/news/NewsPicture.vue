<script setup lang="ts">
// The picture of a news item, by way of your server. Keeps its room free, and gives it back when there is none.
import { useIntersectionObserver } from '@vueuse/core'
import { onUnmounted, ref, useTemplateRef } from 'vue'
import { SERVER } from '@/lib/route'
import { inTurn } from '@/lib/turns'

const props = defineProps<{ id: number }>()
const box = useTemplateRef('box')
const src = ref('')
const state = ref<'wait' | 'ok' | 'none'>('wait')
let done = () => {}
const { stop } = useIntersectionObserver(
  box,
  ([e]) => {
    if (!e.isIntersecting) return
    stop()
    done = inTurn(() => {
      src.value = `${SERVER}/files.php?news=${props.id}`
    })
  },
  { rootMargin: '300px' },
)
const finish = (s: 'ok' | 'none') => {
  state.value = s
  done()
}
onUnmounted(() => done())
</script>

<template>
  <div v-if="state !== 'none'" ref="box" class="aspect-video w-20 shrink-0 overflow-hidden rounded-md bg-muted sm:w-32">
    <img
      v-if="src"
      :src="src"
      alt=""
      class="size-full object-cover"
      :class="{ 'opacity-0': state === 'wait' }"
      @load="finish('ok')"
      @error="finish('none')"
    />
  </div>
</template>
