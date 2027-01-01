<script setup lang="ts">
// A date, always written as yyyy-mm-dd. Browsers show their own date box in the order of the
// computer's language, so this is a text box with the browser's calendar behind a button.
import { CalendarDays } from '@lucide/vue'
import { ref, watch } from 'vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { readDate } from '@/lib/model'

defineOptions({ inheritAttrs: false })
const value = defineModel<string>({ required: true })
const text = ref(value.value)
const picker = ref<HTMLInputElement>()
watch(value, v => {
  if (readDate(text.value) !== v) text.value = v
})
const type = (s: string) => {
  // 20270314 becomes 2027-03-14 while typing
  if (/^\d{8}$/.test(s)) s = readDate(s) || s
  text.value = s
  value.value = readDate(s) || s
}
const tidy = () => {
  text.value = readDate(text.value) || text.value
}
const open = () => {
  try {
    picker.value?.showPicker()
  } catch {
    picker.value?.focus()
  }
}
</script>

<template>
  <div class="relative">
    <Input
      v-bind="$attrs"
      :model-value="text"
      placeholder="yyyy-mm-dd"
      inputmode="numeric"
      maxlength="10"
      autocomplete="off"
      class="pr-11"
      @update:model-value="type(String($event))"
      @blur="tidy"
    />
    <input
      ref="picker"
      type="date"
      tabindex="-1"
      aria-hidden="true"
      class="pointer-events-none absolute right-0 bottom-0 size-10 opacity-0"
      :value="readDate(text)"
      @input="type(($event.target as HTMLInputElement).value)"
    />
    <Button
      type="button"
      variant="ghost"
      size="icon"
      class="absolute top-0 right-0"
      aria-label="Open the calendar"
      @click="open"
      ><CalendarDays
    /></Button>
  </div>
</template>
