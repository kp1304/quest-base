<script setup lang="ts">
// Where your own AI chat is, such as Open WebUI. With an address here, the menu gets a link to it.
import { ref, watch } from 'vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import { app, say } from '@/lib/store'

const url = ref(app.chat)
const error = ref('')
// The address comes from the server a moment after the page opens.
watch(
  () => app.chat,
  c => (url.value = c),
)
const save = () => {
  error.value = ''
  api({ op: 'ai_chat', url: url.value }).then(
    j => {
      app.chat = url.value = j.chat
      say(j.chat ? 'Open WebUI is in the menu now.' : 'Open WebUI is out of the menu.')
    },
    x => (error.value = x.message),
  )
}
</script>

<template>
  <Section title="Open WebUI" description="Puts a link to your own Open WebUI in the menu, next to Chat.">
    <form class="grid gap-3 px-2" novalidate @submit.prevent="save">
      <Field :data-invalid="!!error || undefined"
        ><FieldLabel for="chat">Address</FieldLabel
        ><Input
          id="chat"
          v-model="url"
          type="url"
          inputmode="url"
          autocomplete="off"
          placeholder="http://192.168.196.5:3000"
          :aria-invalid="!!error || undefined"
        /><FieldError v-if="error">{{ error }}</FieldError
        ><FieldDescription
          >It opens in a new tab, on devices that can reach that address. Empty takes the link away. That chat talks to
          Ollama by itself, so it does not stop for games or heat.</FieldDescription
        ></Field
      >
      <Button type="submit" variant="secondary" class="w-fit">Save</Button>
    </form>
  </Section>
</template>
