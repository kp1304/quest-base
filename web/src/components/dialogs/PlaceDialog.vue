<script setup lang="ts">
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { clean, uid } from '@/lib/model'
import { app, change } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

const at = JSON.parse(ui.arg)
const old = app.items[at.id]
const name = ref(old?.name || '')
const r = ref(String(old?.r || 150))
const error = ref('')
const save = () => {
  if (!name.value.trim()) return void (error.value = 'Give it a name first.')
  change(
    [[at.id || uid(), clean('place', { ...at, ...old, name: name.value, r: +r.value })]],
    `Every visit here is now called ${name.value.trim()}.`,
  )
  closeDialog()
}
const forget = () => {
  change([[at.id, null]], `${old.name} is no longer named. Your visits stay.`)
  closeDialog()
}
</script>

<template>
  <AppDialog
    open
    :title="old ? `Rename ${old.name}` : 'Name this place'"
    description="The name counts for every day, before and after today."
    @close="closeDialog"
  >
    <form id="place" class="grid gap-4" novalidate @submit.prevent="save">
      <Field class="gap-1.5" :data-invalid="!!error || undefined"
        ><FieldLabel for="place-name">Name</FieldLabel
        ><Input
          id="place-name"
          v-model="name"
          placeholder="Home"
          autocomplete="off"
          :aria-invalid="!!error || undefined"
        /><FieldError v-if="error">{{ error }}</FieldError></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="place-r">How big it is</FieldLabel
        ><NativeSelect id="place-r" v-model="r"
          ><option value="75">A house (75 m)</option>
          <option value="150">A building with its grounds (150 m)</option>
          <option value="400">A campus or mall (400 m)</option>
          <option value="1000">A neighbourhood (1 km)</option></NativeSelect
        ></Field
      >
    </form>
    <template #footer
      ><Button type="submit" form="place">Save</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Cancel</Button
      ><Button v-if="old" type="button" variant="destructive" @click="forget">Remove the name</Button></template
    >
  </AppDialog>
</template>
