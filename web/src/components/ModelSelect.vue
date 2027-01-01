<script setup lang="ts">
// Which model on which of your computers does a kind of work, or none.
import { computed } from 'vue'
import StoreLink from '@/components/StoreLink.vue'
import { Field, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { app, hostHere } from '@/lib/store'

export interface Worker {
  host: string
  model: string
}
const props = defineProps<{ id: string; chosen?: Worker | null }>()
const emit = defineEmits<{ choose: [Worker] }>()
const models = computed(() =>
  app.helpers
    .filter(h => hostHere(h.host) || h.host === props.chosen?.host)
    .flatMap(h => h.models.map(m => ({ value: `${h.host}|${m}`, name: `${m} on ${h.host}` }))),
)
const pick = (v: string) => {
  const i = v.indexOf('|')
  emit('choose', { host: v.slice(0, Math.max(0, i)), model: i < 0 ? '' : v.slice(i + 1) })
}
const value = computed(() => (props.chosen?.model ? `${props.chosen.host}|${props.chosen.model}` : ''))
</script>

<template>
  <div v-if="!models.length && !value" class="grid justify-items-start gap-3">
    <p>No AI is connected yet. Install Ollama with a model on a connected computer, and it shows up here.</p>
    <StoreLink href="https://ollama.com/download" icon="download" note="Download" store="Ollama" />
  </div>
  <Field v-else class="gap-1.5"
    ><FieldLabel :for="id">Model</FieldLabel>
    <NativeSelect :id="id" :model-value="value" @update:model-value="pick(String($event || ''))"
      ><option value="">Off</option>
      <option v-if="value && !models.some(m => m.value === value)" :value="value">
        {{ chosen!.model }} on {{ chosen!.host }} (not there now)
      </option>
      <option v-for="m in models" :key="m.value" :value="m.value">{{ m.name }}</option></NativeSelect
    >
  </Field>
</template>
