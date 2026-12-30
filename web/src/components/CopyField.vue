<script setup lang="ts">
import { Check, Copy } from '@lucide/vue'
import { ref, useId } from 'vue'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'

const props = withDefaults(defineProps<{ label: string, text: string, rows?: number }>(), { rows: 1 })
const id = useId(), done = ref(false)
const copy = async () => {
  try { await navigator.clipboard.writeText(props.text) }
  catch { document.querySelector<HTMLTextAreaElement>(`#${CSS.escape(id)}`)?.select(); document.execCommand('copy') }
  done.value = true
  setTimeout(() => done.value = false, 2000)
}
</script>

<template>
  <div class="grid gap-1.5">
    <Label :for="id">{{ label }}</Label>
    <div class="flex items-start gap-2">
      <Textarea :id="id" :model-value="text" :rows="rows" readonly spellcheck="false" class="min-h-10 resize-none break-all" />
      <Button type="button" variant="secondary" @click="copy"><component :is="done ? Check : Copy" />{{ done ? 'Copied' : 'Copy' }}</Button>
    </div>
  </div>
</template>
