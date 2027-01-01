<script setup lang="ts">
// One line to copy, however long the text is. A text with several lines is still copied whole.
import { Check, Copy } from '@lucide/vue'
import { ref, useId } from 'vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'

const props = defineProps<{ label: string; text: string }>()
const id = useId()
const done = ref(false)
const box = () => document.getElementById(id) as HTMLInputElement | null
const whole = (e: ClipboardEvent) => {
  const i = box()
  if (!i || i.selectionStart !== 0 || i.selectionEnd !== i.value.length) return
  e.clipboardData?.setData('text/plain', props.text)
  e.preventDefault()
}
const copy = async () => {
  try {
    await navigator.clipboard.writeText(props.text)
  } catch {
    box()?.focus()
    box()?.select()
    document.execCommand('copy')
  }
  done.value = true
  setTimeout(() => (done.value = false), 2000)
}
</script>

<template>
  <div class="grid gap-1.5">
    <Label :for="id">{{ label }}</Label>
    <div class="flex items-center gap-2">
      <Input
        :id="id"
        type="text"
        :model-value="text.replace(/\s*\n\s*/g, ' ')"
        readonly
        spellcheck="false"
        autocomplete="off"
        class="flex-1 text-ellipsis"
        @focus="box()?.select()"
        @copy="whole"
      />
      <Button type="button" variant="secondary" class="h-10 min-w-24 pointer-coarse:h-11" @click="copy"
        ><component :is="done ? Check : Copy" />{{ done ? 'Copied' : 'Copy' }}</Button
      >
    </div>
  </div>
</template>
