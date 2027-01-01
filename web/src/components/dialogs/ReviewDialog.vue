<script setup lang="ts">
// What the AI understood, to check and correct before it is saved.
import { TriangleAlert, X } from '@lucide/vue'
import { nextTick, reactive, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import DataField from '@/components/DataField.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import type { Entry } from '@/lib/ai'
import { FIELDS, getField, setField } from '@/lib/fields'
import { readDate, TYPE_NAME } from '@/lib/model'
import { app, cancelJob, saveReview } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const entries = ref<Entry[]>(JSON.parse(JSON.stringify(app.review!.entries)))
const errors = reactive<Record<string, string>>({})
const saving = ref(false)
const kind = (e: Entry) =>
  (({ license: 'licence', domain: 'domain' }) as Record<string, string>)[e.item.kind] || TYPE_NAME[e.item.t]
const TITLE = { add: 'New', update: 'Change', complete: 'Complete', delete: 'Delete' }
/** The new item in this same list that something belongs to. It cannot be picked from the gear yet. */
const parent = (e: Entry) => entries.value.find(x => x.op === 'add' && x.id === e.item.asset)
const fields = (e: Entry) =>
  ['complete', 'delete'].includes(e.op)
    ? []
    : FIELDS[e.item.t].filter(
        f => e.fields.includes(f.key) && (!f.show || f.show(e.item)) && !(f.kind === 'gear' && parent(e)),
      )
const set = (e: Entry, key: string, x: any) => {
  setField(e.item, key, x)
  delete errors[e.id + key]
}
const leaveOut = (e: Entry) => {
  entries.value = entries.value
    .filter(x => x !== e)
    .map(x => (x.item.asset === e.id && e.op === 'add' ? { ...x, item: { ...x.item, asset: '' } } : x))
}
const save = async () => {
  for (const k in errors) delete errors[k]
  for (const e of entries.value) {
    if (['complete', 'delete'].includes(e.op)) continue
    if (!e.item.name.trim()) errors[e.id + 'name'] = 'Give it a name first.'
    for (const f of fields(e))
      if (f.kind === 'date' && getField(e.item, f.key) && !readDate(getField(e.item, f.key)))
        errors[e.id + f.key] = 'Write it as yyyy-mm-dd, like 2027-03-14.'
  }
  if (Object.keys(errors).length) {
    await nextTick()
    return document.querySelector<HTMLElement>('#review [aria-invalid=true]')?.focus()
  }
  saving.value = true
  await saveReview(JSON.parse(JSON.stringify(entries.value)))
  saving.value = false
}
</script>

<template>
  <AppDialog open title="Is this right?" :description="`You said: “${app.review!.label}”`" @close="closeDialog">
    <p class="wrap-anywhere">Nothing is saved yet. The AI says: “{{ app.review!.message }}”</p>
    <form id="review" class="grid gap-4" novalidate autocomplete="off" @submit.prevent="save">
      <section
        v-for="e in entries"
        :key="e.id"
        class="grid gap-3 rounded-lg border p-4"
        :aria-label="`${TITLE[e.op]} ${kind(e)}: ${e.item.name}`"
      >
        <div class="flex items-center justify-between gap-3">
          <h3 class="text-sm font-medium" :class="e.op === 'delete' && 'text-destructive'">
            {{ TITLE[e.op] }} {{ kind(e) }}
          </h3>
          <Button type="button" size="sm" variant="ghost" :aria-label="`Leave out ${e.item.name}`" @click="leaveOut(e)"
            ><X />Leave out</Button
          >
        </div>
        <p v-if="['complete', 'delete'].includes(e.op)" class="font-bold wrap-anywhere">{{ e.item.name }}</p>
        <template v-else>
          <Field class="gap-1.5" :data-invalid="!!errors[e.id + 'name'] || undefined">
            <FieldLabel :for="e.id + '-name'" class="text-sm leading-snug text-muted-foreground">Name</FieldLabel>
            <Input
              :id="e.id + '-name'"
              v-model="e.item.name"
              maxlength="160"
              :aria-invalid="!!errors[e.id + 'name'] || undefined"
              @update:model-value="delete errors[e.id + 'name']"
            />
            <FieldError v-if="errors[e.id + 'name']">{{ errors[e.id + 'name'] }}</FieldError>
          </Field>
          <div v-if="fields(e).length" class="grid items-start gap-4 sm:grid-cols-2">
            <DataField
              v-for="f in fields(e)"
              :key="f.key"
              :field="f"
              editing
              :error="errors[e.id + f.key]"
              :model-value="f.kind === 'steps' ? e.item.steps || [] : getField(e.item, f.key)"
              @update:model-value="set(e, f.key, $event)"
            />
          </div>
          <p v-if="parent(e)" class="text-sm text-muted-foreground">Belongs to {{ parent(e)!.item.name }}, above.</p>
        </template>
        <p v-for="n in e.notes" :key="n" class="flex gap-2 text-sm">
          <TriangleAlert class="mt-0.5 size-4 shrink-0" />{{ n }}
        </p>
      </section>
      <p v-if="!entries.length" class="text-muted-foreground">Nothing left to save.</p>
    </form>
    <template #footer>
      <Button type="submit" form="review" :disabled="saving || !entries.length">Save</Button>
      <Button type="button" variant="secondary" @click="closeDialog">Later</Button>
      <Button type="button" variant="ghost" class="ml-auto" @click="cancelJob(app.review!.id)">Discard</Button>
    </template>
  </AppDialog>
</template>
