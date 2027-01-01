<script setup lang="ts">
// What you call a drive, where you keep it, and whether that is away from home.
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import type { Drive } from '@/lib/drives'
import { DRIVE_KINDS, foundLook, fullName, LOOKS } from '@/lib/drives'
import { AREAS } from '@/lib/model'

const props = defineProps<{ drive: Drive }>()
const emit = defineEmits<{ close: []; save: [v: Record<string, any>]; remove: [] }>()
const d = ref({
  name: props.drive.name,
  kind: props.drive.kind,
  look: props.drive.look,
  place: props.drive.place,
  area: props.drive.area,
  offsite: props.drive.offsite,
})
const wrong = ref('')
const save = () => (d.value.name.trim() ? emit('save', { ...d.value }) : (wrong.value = 'Give it a name first.'))
</script>

<template>
  <AppDialog
    open
    :title="fullName(drive)"
    description="This helps you find it again, and is used to check your backups."
    @close="emit('close')"
  >
    <form id="drive" class="grid gap-4" novalidate autocomplete="off" @submit.prevent="save">
      <Field class="gap-1.5" :data-invalid="!!wrong || undefined"
        ><FieldLabel for="d-name">Name</FieldLabel
        ><Input id="d-name" v-model="d.name" :aria-invalid="!!wrong || undefined" /><FieldError v-if="wrong">{{
          wrong
        }}</FieldError></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="d-kind">How it is connected</FieldLabel
        ><NativeSelect id="d-kind" v-model="d.kind"
          ><option v-for="(l, k) in DRIVE_KINDS" :key="k" :value="k">{{ l }}</option></NativeSelect
        ></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="d-look">What it is</FieldLabel
        ><NativeSelect id="d-look" v-model="d.look"
          ><option value="">
            {{ LOOKS[foundLook(drive)] ? `As found: ${LOOKS[foundLook(drive)]}` : 'Not known yet' }}
          </option>
          <option v-for="(l, k) in LOOKS" :key="k" :value="k">{{ l }}</option></NativeSelect
        ></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="d-place">Where you keep it</FieldLabel
        ><Input id="d-place" v-model="d.place" placeholder="Desk drawer, blue box"
      /></Field>
      <Field class="gap-1.5"
        ><FieldLabel for="d-area">Personal or work</FieldLabel
        ><NativeSelect id="d-area" v-model="d.area"
          ><option value="">Same as its computer</option>
          <option v-for="(l, k) in AREAS" :key="k" :value="k">{{ l }}</option></NativeSelect
        ></Field
      >
      <label class="flex items-start gap-3"
        ><Checkbox v-model="d.offsite" class="mt-1" /><span class="min-w-0"
          >It is kept away from home<span class="block text-sm text-muted-foreground"
            >At another address, or in a cloud that does not run at your place. A fire or theft at home would not touch
            it.</span
          ></span
        ></label
      >
    </form>
    <template #footer
      ><Button type="submit" form="drive">Save</Button
      ><Button type="button" variant="secondary" @click="emit('close')">Cancel</Button
      ><Button type="button" variant="destructive" class="ml-auto" @click="emit('remove')">Remove</Button></template
    >
  </AppDialog>
</template>
