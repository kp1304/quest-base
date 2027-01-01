<script setup lang="ts">
// Asks for one name, for a new folder or a new name. `save` may refuse by throwing; then its message is shown.
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'

const props = defineProps<{
  title: string
  description?: string
  label: string
  button: string
  start: string
  save: (name: string) => Promise<void>
}>()
const emit = defineEmits<{ close: [] }>()
const name = ref(props.start)
const wrong = ref('')
const submit = async () => {
  try {
    await props.save(name.value.trim())
    emit('close')
  } catch (x: any) {
    wrong.value = x.message
  }
}
</script>

<template>
  <AppDialog open :title="title" :description="description" @close="emit('close')">
    <form id="naming" novalidate @submit.prevent="submit">
      <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
        ><FieldLabel for="file-name">{{ label }}</FieldLabel
        ><Input id="file-name" v-model="name" autocomplete="off" :aria-invalid="!!wrong || undefined" /><FieldError
          v-if="wrong"
          >{{ wrong }}</FieldError
        ></Field
      >
    </form>
    <template #footer
      ><Button type="submit" form="naming">{{ button }}</Button
      ><Button type="button" variant="secondary" @click="emit('close')">Cancel</Button></template
    >
  </AppDialog>
</template>
