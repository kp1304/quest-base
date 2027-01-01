<script setup lang="ts">
// Connecting a Synology or another place that speaks WebDAV, Google Drive, or Dropbox.
import { computed, onMounted, ref, watch } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import { api } from '@/lib/api'
import type { Place } from '@/lib/files'
import { say } from '@/lib/store'

const emit = defineEmits<{ close: []; added: [{ id: number; clouds: Place[] }] }>()
const v = ref({ name: 'Synology', url: '', login: '', pass: '' })
const error = ref('')
const busy = ref(false)
/* Google Drive and Dropbox: you sign in there, with an app of your own */
const kind = ref('dav')
const KINDS = [
  ['dav', 'Synology'],
  ['google', 'Google Drive'],
  ['dropbox', 'Dropbox'],
]
const back = ref('')
const apps = ref<string[]>([])
const again = ref(false)
const key = ref('')
const secret = ref('')
onMounted(() =>
  api({ op: 'cloud_why' }).then(
    j => {
      back.value = j.back
      apps.value = j.apps
    },
    () => {},
  ),
)
const known = computed(() => apps.value.includes(kind.value) && !again.value)
watch(kind, k => {
  error.value = ''
  again.value = false
  key.value = secret.value = ''
  v.value.name = KINDS.find(x => x[0] === k)![1]
})
const sign = async () => {
  if (!known.value && (!key.value.trim() || !secret.value.trim())) return void (error.value = 'Fill in both first.')
  error.value = ''
  busy.value = true
  try {
    location.href = (
      await api({
        op: 'cloud_sign',
        kind: kind.value,
        name: v.value.name,
        client: known.value ? '' : key.value,
        secret: known.value ? '' : secret.value,
      })
    ).to
  } catch (x: any) {
    error.value = x.message
    busy.value = false
  }
}
const save = async () => {
  if (!v.value.url.trim()) return void (error.value = 'Fill in the address first.')
  error.value = ''
  busy.value = true
  try {
    const r = await api({ op: 'cloud_add', ...v.value })
    say(`${v.value.name || 'It'} is connected.`)
    emit('added', r)
  } catch (x: any) {
    error.value = x.message
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <AppDialog
    open
    title="Add a place with files"
    description="Look at its files and download them here. Quest base cannot change anything there."
    @close="$emit('close')"
  >
    <!-- Pressing the chosen one again gives an empty value: then it stays chosen. -->
    <ToggleGroup
      type="single"
      variant="outline"
      aria-label="Which place"
      :spacing="1"
      :model-value="kind"
      class="flex-wrap"
      @update:model-value="$event && (kind = String($event))"
      ><ToggleGroupItem
        v-for="[k, n] in KINDS"
        :key="k"
        :value="k"
        class="h-10 bg-card px-3.5 data-[state=on]:border-primary data-[state=on]:bg-primary data-[state=on]:text-primary-foreground pointer-coarse:h-11"
        >{{ n }}</ToggleGroupItem
      ></ToggleGroup
    >
    <template v-if="kind !== 'dav'">
      <section v-if="!known" class="grid gap-3">
        <p v-if="kind === 'google'">
          Google wants everybody to use an app of their own. It is free, and you make it once.
        </p>
        <p v-else>Dropbox needs an app of your own. It is free, and you make it once.</p>
        <ol v-if="kind === 'google'" class="grid list-decimal gap-3 pl-5">
          <li>
            <a
              class="underline underline-offset-4"
              href="https://console.cloud.google.com/projectcreate"
              target="_blank"
              rel="noopener noreferrer"
              >Make a project</a
            >
            called Quest base.
          </li>
          <li>
            <a
              class="underline underline-offset-4"
              href="https://console.cloud.google.com/apis/library/drive.googleapis.com"
              target="_blank"
              rel="noopener noreferrer"
              >Open Google Drive API</a
            >
            and press <b>Enable</b>.
          </li>
          <li>
            <a
              class="underline underline-offset-4"
              href="https://console.cloud.google.com/auth/overview"
              target="_blank"
              rel="noopener noreferrer"
              >Open Google Auth Platform</a
            >
            and press <b>Get started</b>. Choose <b>External</b>. Then, under <b>Audience</b>, press <b>Publish app</b>.
            Without that you have to sign in again every week.
          </li>
          <li>
            Under <b>Clients</b>, make one of the kind <b>Web application</b>. Add this under
            <b>Authorized redirect URIs</b>:<CopyField class="mt-2" label="Return address" :text="back" />
          </li>
          <li>Copy the client ID and the client secret into the boxes below.</li>
        </ol>
        <ol v-else class="grid list-decimal gap-3 pl-5">
          <li>
            <a
              class="underline underline-offset-4"
              href="https://www.dropbox.com/developers/apps/create"
              target="_blank"
              rel="noopener noreferrer"
              >Make an app</a
            >. Choose <b>Scoped access</b> and <b>Full Dropbox</b>, and give it a name nobody else has.
          </li>
          <li>
            Under <b>Permissions</b>, tick <b>files.metadata.read</b> and <b>files.content.read</b>, and press
            <b>Submit</b>. Leave everything with write off.
          </li>
          <li>
            Under <b>Settings</b>, add this at <b>Redirect URIs</b>:<CopyField
              class="mt-2"
              label="Return address"
              :text="back"
            />
          </li>
          <li>Copy the app key and the app secret into the boxes below.</li>
        </ol>
      </section>
      <p v-else>
        It uses the app you made before. Sign in with the account you want to add.
        <button type="button" class="underline underline-offset-4" @click="again = true">Use another app</button>
      </p>
      <form id="sign-cloud" class="grid gap-4" novalidate @submit.prevent="sign">
        <div v-if="!known" class="grid items-start gap-4 min-[24rem]:grid-cols-2">
          <Field class="gap-1.5" :data-invalid="!!error || undefined"
            ><FieldLabel for="app-key">{{ kind === 'google' ? 'Client ID' : 'App key' }}</FieldLabel
            ><Input
              id="app-key"
              v-model="key"
              autocapitalize="none"
              autocomplete="off"
              spellcheck="false"
              :aria-invalid="!!error || undefined"
          /></Field>
          <Field class="gap-1.5" :data-invalid="!!error || undefined"
            ><FieldLabel for="app-secret">{{ kind === 'google' ? 'Client secret' : 'App secret' }}</FieldLabel
            ><Input
              id="app-secret"
              v-model="secret"
              type="password"
              autocomplete="off"
              :aria-invalid="!!error || undefined"
          /></Field>
        </div>
        <FieldError v-if="error">{{ error }}</FieldError>
        <Field class="gap-1.5"
          ><FieldLabel for="sign-name">Call it</FieldLabel
          ><Input id="sign-name" v-model="v.name" maxlength="40" autocomplete="off"
        /></Field>
      </form>
      <p class="text-sm text-muted-foreground">
        <template v-if="kind === 'google'"
          >Google then warns that it has not checked this app. That is right, because it is yours: press
          <b>Advanced</b>, and go on. </template
        >The secret and the sign-in are kept encrypted on your server, and left out of the daily copy.
      </p>
    </template>
    <template v-else>
      <section class="grid gap-2">
        <h3 class="font-bold">First, on the Synology</h3>
        <ol class="grid list-decimal gap-2 pl-5">
          <li>In <b>Package Center</b>, install <b>WebDAV Server</b>. Open it and turn on HTTPS, on port 5006.</li>
          <li>
            In <b>Control Panel</b>, <b>User &amp; Group</b>, make a user such as <b>quest</b>. Give it
            <b>Read only</b> on the folders you want to see here, and no access to the rest.
          </li>
        </ol>
        <p class="text-sm text-muted-foreground">
          Do not use your own account. With a user that can only read, a stolen password cannot delete or change
          anything.
        </p>
      </section>
      <form id="add-cloud" class="grid gap-4" novalidate @submit.prevent="save">
        <Field class="gap-1.5" :data-invalid="!!error || undefined"
          ><FieldLabel for="cloud-url">Its address at home</FieldLabel
          ><Input
            id="cloud-url"
            v-model="v.url"
            inputmode="url"
            placeholder="192.168.1.5"
            autocapitalize="none"
            autocomplete="off"
            spellcheck="false"
            :aria-invalid="!!error || undefined"
          /><FieldError v-if="error">{{ error }}</FieldError
          ><FieldDescription v-else
            >Your server has to be able to reach it. Port 5006 is found by itself.</FieldDescription
          ></Field
        >
        <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
          <Field class="gap-1.5"
            ><FieldLabel for="cloud-login">User</FieldLabel
            ><Input
              id="cloud-login"
              v-model="v.login"
              placeholder="quest"
              autocapitalize="none"
              autocomplete="off"
              spellcheck="false"
          /></Field>
          <Field class="gap-1.5"
            ><FieldLabel for="cloud-pass">Password</FieldLabel
            ><Input id="cloud-pass" v-model="v.pass" type="password" autocomplete="new-password"
          /></Field>
        </div>
        <Field class="gap-1.5"
          ><FieldLabel for="cloud-name">Call it</FieldLabel
          ><Input id="cloud-name" v-model="v.name" maxlength="40" autocomplete="off"
        /></Field>
      </form>
      <p class="text-sm text-muted-foreground">
        The password is kept encrypted on your server. Other places that offer WebDAV work too.
      </p>
    </template>
    <template #footer
      ><Button v-if="kind !== 'dav'" type="submit" form="sign-cloud" :disabled="busy">{{
        busy ? 'One moment…' : `Sign in at ${kind === 'google' ? 'Google' : 'Dropbox'}`
      }}</Button
      ><Button v-else type="submit" form="add-cloud" :disabled="busy">{{ busy ? 'Looking for it…' : 'Connect' }}</Button
      ><Button type="button" variant="secondary" @click="$emit('close')">Cancel</Button></template
    >
  </AppDialog>
</template>
