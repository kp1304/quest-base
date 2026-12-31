<script setup lang="ts">
// Connecting a Synology, or another place that speaks WebDAV.
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import type { Place } from '@/lib/files'
import { say } from '@/lib/store'

const emit = defineEmits<{ close: [], added: [{ id: number, clouds: Place[] }] }>()
const v = ref({ name: 'Synology', url: '', login: '', pass: '' }), error = ref(''), busy = ref(false)
const save = async () => {
  if (!v.value.url.trim()) return void (error.value = 'Fill in the address first.')
  error.value = ''; busy.value = true
  try { const r = await api({ op: 'cloud_add', ...v.value }); say(`${v.value.name || 'It'} is connected.`); emit('added', r) }
  catch (x: any) { error.value = x.message }
  finally { busy.value = false }
}
</script>

<template>
  <AppDialog open title="Connect a Synology" description="Look at its files and download them here. Quest base cannot change anything on it." @close="$emit('close')">
    <section class="grid gap-2">
      <h3 class="font-bold">First, on the Synology</h3>
      <ol class="grid list-decimal gap-2 pl-5">
        <li>In <b>Package Center</b>, install <b>WebDAV Server</b>. Open it and turn on HTTPS, on port 5006.</li>
        <li>In <b>Control Panel</b>, <b>User &amp; Group</b>, make a user such as <b>quest</b>. Give it <b>Read only</b> on the folders you want to see here, and no access to the rest.</li>
      </ol>
      <p class="text-sm text-muted-foreground">Do not use your own account. With a user that can only read, a stolen password cannot delete or change anything.</p>
    </section>
    <form id="add-cloud" class="grid gap-4" novalidate @submit.prevent="save">
      <Field class="gap-1.5" :data-invalid="!!error || undefined"><FieldLabel for="cloud-url">Its address at home</FieldLabel><Input id="cloud-url" v-model="v.url" inputmode="url" placeholder="192.168.1.5" autocapitalize="none" autocomplete="off" spellcheck="false" :aria-invalid="!!error || undefined" /><FieldError v-if="error">{{ error }}</FieldError><FieldDescription v-else>Your server has to be able to reach it. Port 5006 is found by itself.</FieldDescription></Field>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"><FieldLabel for="cloud-login">User</FieldLabel><Input id="cloud-login" v-model="v.login" placeholder="quest" autocapitalize="none" autocomplete="off" spellcheck="false" /></Field>
        <Field class="gap-1.5"><FieldLabel for="cloud-pass">Password</FieldLabel><Input id="cloud-pass" v-model="v.pass" type="password" autocomplete="new-password" /></Field>
      </div>
      <Field class="gap-1.5"><FieldLabel for="cloud-name">Call it</FieldLabel><Input id="cloud-name" v-model="v.name" maxlength="40" autocomplete="off" /></Field>
    </form>
    <p class="text-sm text-muted-foreground">The password is kept encrypted on your server. Other places that offer WebDAV work too.</p>
    <template #footer><Button type="submit" form="add-cloud" :disabled="busy">{{ busy ? 'Looking for it…' : 'Connect' }}</Button><Button type="button" variant="secondary" @click="$emit('close')">Cancel</Button></template>
  </AppDialog>
</template>
