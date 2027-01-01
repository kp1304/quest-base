<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import { guessGear, readScan, scanEdits, scanMessage } from '@/lib/scans'
import { app, change, gear } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

// a scan that a helper sent, or one pasted by hand
const sent = computed(() => (ui.arg && app.items[ui.arg]?.t === 'scan' ? app.items[ui.arg].data : null))
const text = ref('')
const to = ref('')
const error = ref('')
watch(
  [text, sent],
  () => {
    error.value = ''
    try {
      to.value = guessGear(app.items, readScan(sent.value || text.value).host)
    } catch {}
  },
  { immediate: true },
)
const submit = () => {
  let j
  try {
    j = readScan(sent.value ? JSON.parse(JSON.stringify(sent.value)) : text.value)
  } catch {
    error.value = 'That is not a full scan result. Run the script again and paste everything it copied.'
    return
  }
  const ed = scanEdits(app.items, j, to.value)
  if (sent.value) ed.push([ui.arg, null])
  closeDialog()
  change(ed, scanMessage(j, ed))
}
</script>

<template>
  <AppDialog
    open
    :title="sent ? `New scan from ${sent.host}` : 'Import a scan'"
    :description="
      sent
        ? 'Choose which gear it is. Later scans from it update by themselves.'
        : 'Run the Quest helper script with the word copy on that computer, then paste the result here.'
    "
    @close="closeDialog"
  >
    <form id="scan" class="grid gap-4" novalidate @submit.prevent="submit">
      <Field v-if="!sent" :data-invalid="!!error || undefined">
        <FieldLabel for="scan-text">Scan result</FieldLabel>
        <Textarea
          id="scan-text"
          v-model="text"
          rows="5"
          spellcheck="false"
          class="max-h-60"
          :aria-invalid="!!error || undefined"
          aria-describedby="scan-error"
        />
        <FieldError v-if="error" id="scan-error">{{ error }}</FieldError>
      </Field>
      <Field>
        <FieldLabel for="scan-to">Which gear is this?</FieldLabel>
        <NativeSelect id="scan-to" v-model="to"
          ><option value="">New gear</option>
          <option v-for="g in gear" :key="g.id" :value="g.id">{{ g.name }}</option></NativeSelect
        >
      </Field>
    </form>
    <template #footer
      ><Button type="submit" form="scan">{{ sent ? 'Save' : 'Import' }}</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Cancel</Button></template
    >
  </AppDialog>
</template>
