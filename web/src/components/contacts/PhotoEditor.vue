<script setup lang="ts">
// Puts a face in the middle: move the picture with a finger, the mouse or the arrow keys, and make it larger.
import { onUnmounted, ref, watchEffect } from 'vue'
import { drawPhoto, photoData } from '@/lib/contacts'

const props = defineProps<{ picture: ImageBitmap }>()
const canvas = ref<HTMLCanvasElement>()
const zoom = ref(1)
/** Which part is shown, from 0 to 1. Faces are mostly in the upper half of a photo. */
const x = ref(0.5)
const y = ref(props.picture.height > props.picture.width ? 0.25 : 0.5)
watchEffect(() => canvas.value && drawPhoto(canvas.value, props.picture, zoom.value, x.value, y.value), {
  flush: 'post',
})
onUnmounted(() => props.picture.close())
/** Moves by a part of the circle. */
const move = (dx: number, dy: number) => {
  const { width, height } = props.picture
  const side = Math.min(width, height) / zoom.value
  const to = (v: number, d: number, size: number) =>
    size > side ? Math.min(1, Math.max(0, v - (d * side) / (size - side))) : v
  x.value = to(x.value, dx, width)
  y.value = to(y.value, dy, height)
}
const drag = (e: PointerEvent) => {
  const size = canvas.value!.clientWidth
  if (e.buttons) move(e.movementX / size, e.movementY / size)
}
const KEYS: Record<string, [number, number]> = {
  ArrowLeft: [0.05, 0],
  ArrowRight: [-0.05, 0],
  ArrowUp: [0, 0.05],
  ArrowDown: [0, -0.05],
}
const key = (e: KeyboardEvent) => {
  const k = KEYS[e.key]
  if (!k) return
  e.preventDefault()
  move(...k)
}
defineExpose({ data: () => photoData(canvas.value!) })
</script>

<template>
  <div class="grid justify-items-center gap-3">
    <canvas
      ref="canvas"
      tabindex="0"
      role="img"
      aria-label="The photo. Move it with the arrow keys."
      class="size-44 cursor-move touch-none rounded-full outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
      @pointerdown="canvas!.setPointerCapture($event.pointerId)"
      @pointermove="drag"
      @keydown="key"
    />
    <label class="flex w-full max-w-64 items-center gap-3 text-sm"
      >Size<input
        v-model.number="zoom"
        type="range"
        min="1"
        max="5"
        step="0.05"
        class="min-w-0 flex-1 accent-primary"
      />
    </label>
  </div>
</template>
