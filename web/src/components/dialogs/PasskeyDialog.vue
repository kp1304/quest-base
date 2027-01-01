<script setup lang="ts">
import { nextTick, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import type { PasskeyList } from '@/lib/passkeys'
import { addPasskey, deviceName, passkeyError } from '@/lib/passkeys'
import { app, say } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const emit = defineEmits<{ added: [list: PasskeyList] }>()
const name = ref(deviceName())
const code = ref('')
const needCode = ref(false)
const error = ref('')
const busy = ref(false)
const submit = async () => {
  busy.value = true
  error.value = ''
  try {
    const j = await addPasskey(name.value, code.value)
    if (!j) {
      needCode.value = true
      await nextTick()
      document.getElementById('pk-code')?.focus()
    } else {
      app.passkeys = j.passkeys.length
      emit('added', j)
      closeDialog()
      say('Passkey added. Next time you can sign in with it.')
    }
  } catch (x) {
    error.value = passkeyError(x)
    code.value = ''
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <AppDialog
    open
    title="Add a passkey"
    description="Sign in on this device with your fingerprint, face or PIN. Your password and code keep working as a backup."
    @close="closeDialog"
  >
    <form id="passkey" class="grid gap-4" novalidate @submit.prevent="submit">
      <Field
        ><FieldLabel for="pk-name">Name for this device</FieldLabel><Input id="pk-name" v-model="name" maxlength="60"
      /></Field>
      <Field v-if="needCode"
        ><FieldLabel for="pk-code">Code from your authenticator app, to be sure it is you</FieldLabel
        ><Input id="pk-code" v-model="code" inputmode="numeric" autocomplete="one-time-code" maxlength="7"
      /></Field>
      <FieldError v-if="error">{{ error }}</FieldError>
    </form>
    <template #footer
      ><Button type="submit" form="passkey" :disabled="busy">Add this device</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Cancel</Button></template
    >
  </AppDialog>
</template>
