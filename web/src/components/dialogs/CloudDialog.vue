<script setup lang="ts">
// Connecting to Nextcloud, and the daily backup into it.
import { onUnmounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import type { Cloud } from '@/lib/files'
import { clock } from '@/lib/model'
import { fail, say } from '@/lib/store'
import { closeDialog, confirm } from '@/lib/ui'

const cloud = defineModel<Cloud>({ required: true })
const url = ref('')
const error = ref('')
const login = ref('')
const busy = ref(false)
let timer = 0
onUnmounted(() => clearInterval(timer))
const start = async () => {
  error.value = ''
  busy.value = true
  try {
    login.value = (await api({ op: 'nc_start', url: url.value })).login
    timer = window.setInterval(async () => {
      try {
        const j = await api({ op: 'nc_poll' })
        if (j.waiting) return
        clearInterval(timer)
        cloud.value = j
        login.value = ''
        say('Nextcloud is connected.')
      } catch (x: any) {
        if (x.status === 410) {
          clearInterval(timer)
          login.value = ''
          error.value = x.message
        }
      }
    }, 3000)
  } catch (x: any) {
    error.value = x.message
  } finally {
    busy.value = false
  }
}
const setBackup = (on: boolean) => api({ op: 'nc_backup', on }).then(j => (cloud.value = j), fail)
const now = async () => {
  busy.value = true
  try {
    cloud.value = await api({ op: 'nc_backup' })
    if (cloud.value.trouble) fail(cloud.value.trouble)
    else say('Backed up.')
  } catch (x) {
    fail(x)
  } finally {
    busy.value = false
  }
}
const off = async () => {
  if (
    await confirm({
      title: 'Disconnect Nextcloud?',
      text: 'Quest base forgets its login. Your files and backups there stay.',
      yes: 'Disconnect',
      danger: true,
    })
  )
    api({ op: 'nc_off' }).then(j => {
      cloud.value = j
      closeDialog()
    }, fail)
}
</script>

<template>
  <AppDialog
    open
    :title="cloud.base ? 'Nextcloud' : 'Connect Nextcloud'"
    :description="
      cloud.base
        ? `Connected to ${cloud.base.replace(/^https?:\/\//, '')} as ${cloud.user}.`
        : 'You sign in at Nextcloud itself. Quest base only gets its own app password, which you can take back there at any time.'
    "
    @close="closeDialog"
  >
    <p v-if="cloud.base && !cloud.can_backup">
      The daily copy of Quest base goes to the personal Nextcloud, because it holds both sides.
    </p>
    <template v-else-if="cloud.base">
      <label class="flex items-start gap-3"
        ><Checkbox :model-value="cloud.backup" class="mt-1" @update:model-value="setBackup(!!$event)" /><span
          class="min-w-0"
          >Back up Quest base there every day<span class="block text-sm text-muted-foreground"
            >Everything, including places and app time, into “Quest base backups”. The last 14 days are kept, and one
            from each month.</span
          ></span
        ></label
      >
      <p class="text-sm" role="status">
        {{ cloud.trouble ? `The last backup did not work: ${cloud.trouble}. ` : ''
        }}{{ cloud.backed ? `Last backup: ${clock(cloud.backed)}` : 'No backup yet.' }}
      </p>
    </template>
    <template v-else-if="login">
      <p>Open Nextcloud, sign in if it asks, and press <b>Grant access</b>. This window goes on by itself.</p>
      <Button as="a" :href="login" target="_blank" rel="noopener" class="w-fit">Open Nextcloud</Button>
      <p class="text-sm text-muted-foreground" role="status">Waiting for you to grant access.</p>
    </template>
    <form v-else id="cloud" novalidate @submit.prevent="start">
      <Field class="gap-1.5" :data-invalid="!!error || undefined"
        ><FieldLabel for="cloud-url">Address of your Nextcloud</FieldLabel
        ><Input
          id="cloud-url"
          v-model="url"
          placeholder="cloud.example.com"
          inputmode="url"
          autocapitalize="none"
          autocorrect="off"
          spellcheck="false"
          :aria-invalid="!!error || undefined"
        /><FieldError v-if="error">{{ error }}</FieldError></Field
      >
    </form>
    <template #footer>
      <template v-if="cloud.base"
        ><Button v-if="cloud.can_backup" type="button" :disabled="busy" @click="now">{{
          busy ? 'Backing up' : 'Back up now'
        }}</Button
        ><Button type="button" variant="destructive" @click="off">Disconnect</Button></template
      >
      <Button v-else-if="!login" type="submit" form="cloud" :disabled="busy || !url.trim()">Continue</Button>
      <Button type="button" variant="secondary" @click="closeDialog">Close</Button>
    </template>
  </AppDialog>
</template>
