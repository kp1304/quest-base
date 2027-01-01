<script setup lang="ts">
// Fills in what the browser knows about this phone, then hands over to the normal gear panel.
import { computed, onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { isMobile, today } from '@/lib/model'
import { isPhone, myPhone, phoneInfo, phoneSpec } from '@/lib/phone'
import { newItem, openItem } from '@/lib/route'
import { app, gear } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const here = isPhone()
const phones = computed(() => gear.value.filter(g => isMobile(g)))
const to = ref('')
const ask = ref(false)
const go = async () => {
  const got = here ? await phoneInfo() : {}
  const old = app.items[to.value]
  closeDialog()
  if (old) {
    const spec = { ...old.spec, ...phoneSpec(got, old.spec) }
    if (old.spec?.ram) spec.ram = old.spec.ram
    return openItem(to.value, 'edit', { spec, scanned: today(), thisPhone: true })
  }
  const spec = phoneSpec(got)
  newItem('asset', {
    kind: spec.model === 'iPad' ? 'tablet' : 'phone',
    spec,
    name: here ? spec.model || 'My phone' : '',
    scanned: here ? today() : '',
    thisPhone: here,
  })
}
onMounted(() => {
  if (here && isMobile(app.items[myPhone()])) {
    to.value = myPhone()
    return go()
  }
  if (here && !phones.value.length) return go()
  ask.value = true
})
</script>

<template>
  <AppDialog
    :open="ask"
    :title="here ? 'Add this phone' : 'Add a phone'"
    :description="
      here
        ? 'Your browser fills in what it knows. You check it and add the rest.'
        : 'Open Quest base on the phone itself and press Add, then Phone. Most of it fills itself in. Or type it here.'
    "
    @close="closeDialog"
  >
    <Field v-if="here">
      <FieldLabel for="which">Which gear is this?</FieldLabel>
      <NativeSelect id="which" v-model="to"
        ><option value="">New phone</option>
        <option v-for="g in phones" :key="g.id" :value="g.id">{{ g.name }}</option></NativeSelect
      >
    </Field>
    <template #footer
      ><Button type="button" @click="go">{{ here ? 'Continue' : 'Type it here' }}</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Cancel</Button></template
    >
  </AppDialog>
</template>
