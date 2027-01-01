<script setup lang="ts">
// The steps of a quest. Same rows when viewing (tick them) and when editing (type in them).
import { Plus, X } from '@lucide/vue'
import { nextTick, ref } from 'vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Input } from '@/components/ui/input'

interface Step {
  n: string
  d: boolean
}
defineProps<{ editing: boolean }>()
const emit = defineEmits<{ tick: [index: number, done: boolean] }>()
const steps = defineModel<Step[]>({ required: true })
const list = ref<HTMLElement>()
const set = (i: number, s: Partial<Step>) => (steps.value = steps.value.map((x, n) => (n === i ? { ...x, ...s } : x)))
const add = async () => {
  steps.value = [...steps.value, { n: '', d: false }]
  await nextTick()
  list.value?.querySelector<HTMLInputElement>('li:last-child input[data-slot=input]')?.focus()
}
const enter = (e: KeyboardEvent) => {
  if (!e.isComposing) {
    e.preventDefault()
    add()
  }
}
</script>

<template>
  <div class="grid gap-1.5">
    <ul v-if="steps.length" ref="list" class="grid gap-1.5">
      <li v-for="(s, i) in steps" :key="i" class="flex items-center gap-2">
        <template v-if="editing">
          <Checkbox
            :model-value="s.d"
            :aria-label="`Step ${i + 1} done`"
            @update:model-value="set(i, { d: !!$event })"
          />
          <Input
            :model-value="s.n"
            :aria-label="`Step ${i + 1}`"
            maxlength="160"
            enterkeyhint="next"
            @update:model-value="set(i, { n: String($event) })"
            @keydown.enter="enter"
          />
          <Button
            type="button"
            variant="ghost"
            size="icon"
            :aria-label="`Remove step ${i + 1}`"
            @click="steps = steps.filter((_, n) => n !== i)"
            ><X
          /></Button>
        </template>
        <label v-else class="flex min-h-10 w-full cursor-pointer items-center gap-2 pointer-coarse:min-h-11">
          <Checkbox :model-value="s.d" @update:model-value="emit('tick', i, !!$event)" />
          <span
            class="rounded-md border border-transparent px-3 py-1.5 text-base wrap-anywhere md:text-sm"
            :class="s.d && 'text-muted-foreground line-through'"
            >{{ s.n }}</span
          >
        </label>
      </li>
    </ul>
    <p v-else-if="!editing" class="flex min-h-10 items-center text-muted-foreground">No steps</p>
    <Button v-if="editing" type="button" variant="secondary" size="sm" class="w-fit" @click="add"
      ><Plus />Add a step</Button
    >
  </div>
</template>
