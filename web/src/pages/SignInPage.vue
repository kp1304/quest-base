<script setup lang="ts">
import { KeyRound } from '@lucide/vue'
import { nextTick, onMounted, ref } from 'vue'
import Art from '@/components/Art.vue'
import Skyline from '@/components/Skyline.vue'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import { canPasskey, passkeyError, passkeySignIn } from '@/lib/passkeys'

const props = defineProps<{ passkeys: boolean }>()
const withKey = props.passkeys && canPasskey()
const ask = withKey ? passkeySignIn() : null
const user = ref('')
const password = ref('')
const code = ref('')
const stay = ref(true)
const error = ref('')
const busy = ref(false)
const run = async (f: () => Promise<any>) => {
  busy.value = true
  error.value = ''
  try {
    await f()
    location.reload()
  } catch (x) {
    error.value = passkeyError(x)
    code.value = ''
    busy.value = false
  }
}
const usePassword = () =>
  run(async () => {
    try {
      await api({ op: 'login', user: user.value, password: password.value, code: code.value, stay: stay.value })
    } catch (x) {
      nextTick(() => document.getElementById('code')?.focus())
      throw x
    }
  })
onMounted(() => document.getElementById(withKey ? 'use-key' : 'user')?.focus())
</script>

<template>
  <main class="relative grid min-h-dvh content-start justify-items-center overflow-hidden bg-hero p-4 pt-[14vh]">
    <Skyline />
    <Card class="relative w-full max-w-md gap-4 p-6">
      <form class="grid gap-4" @submit.prevent="usePassword">
        <div class="grid justify-items-center gap-1">
          <Art name="server" class="h-16 w-24" />
          <h1 class="text-2xl font-bold">Quest base</h1>
        </div>
        <Button
          v-if="withKey"
          id="use-key"
          type="button"
          size="lg"
          class="h-13 text-base pointer-coarse:h-13"
          :disabled="busy"
          @click="run(() => ask!(stay))"
          ><KeyRound />Sign in with a passkey</Button
        >
        <FieldError v-if="error">{{ error }}</FieldError>
        <component :is="withKey ? 'details' : 'div'">
          <summary
            v-if="withKey"
            class="flex min-h-11 items-center rounded-md underline underline-offset-4 outline-none focus-visible:ring-3 focus-visible:ring-ring"
          >
            Use your password and code
          </summary>
          <div class="grid gap-4">
            <Field
              ><FieldLabel for="user">Name</FieldLabel
              ><Input
                id="user"
                v-model="user"
                name="username"
                autocomplete="username"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
                required
            /></Field>
            <Field
              ><FieldLabel for="password">Password</FieldLabel
              ><Input
                id="password"
                v-model="password"
                name="password"
                type="password"
                autocomplete="current-password"
                required
            /></Field>
            <Field
              ><FieldLabel for="code">Code from your authenticator app</FieldLabel
              ><Input
                id="code"
                v-model="code"
                name="code"
                inputmode="numeric"
                autocomplete="one-time-code"
                maxlength="7"
                required
            /></Field>
            <Button type="submit" :variant="withKey ? 'secondary' : 'default'" :disabled="busy">Sign in</Button>
          </div>
        </component>
        <label class="flex min-h-11 items-center gap-3 text-sm"
          ><Checkbox v-model="stay" />Stay signed in on this device for 90 days</label
        >
      </form>
    </Card>
  </main>
</template>
