<script setup lang="ts">
// What you like to read about, what you never want to see, and which AI picks.
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import type { Worker } from '@/components/ModelSelect.vue'
import ModelSelect from '@/components/ModelSelect.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldDescription, FieldLabel } from '@/components/ui/field'
import { Textarea } from '@/components/ui/textarea'
import { api } from '@/lib/api'
import type { NewsState } from '@/lib/news'
import { fail, say } from '@/lib/store'

const props = defineProps<{ state: NewsState }>()
const emit = defineEmits<{ close: []; saved: [state: NewsState] }>()
const likes = ref(props.state.likes)
const find = ref(props.state.find)
const block = ref(props.state.block)
const worker = ref<Worker>(props.state.ai || { host: '', model: '' })
const save = () =>
  api({ op: 'news_set', ...worker.value, likes: likes.value, find: find.value, block: block.value }).then(s => {
    emit('saved', s)
    if (s.ai && s.waiting) say('Your AI starts the next time that computer is idle.')
  }, fail)
</script>

<template>
  <AppDialog
    open
    title="What I like"
    description="Your own AI reads each new item and picks what fits. Only the text of the news goes to that computer."
    @close="emit('close')"
  >
    <form id="taste" class="grid gap-5" @submit.prevent="save">
      <Field class="gap-1.5"
        ><FieldLabel for="likes">I like to read about</FieldLabel
        ><Textarea
          id="likes"
          v-model="likes"
          rows="3"
          maxlength="600"
          placeholder="Laravel, self-hosting, space games, working abroad"
        /><FieldDescription
          >In your own words, in English or Indonesian. Personal and work each have their own.</FieldDescription
        ></Field
      >
      <Field class="gap-1.5"
        ><FieldLabel for="block">Never show me</FieldLabel
        ><Textarea
          id="block"
          v-model="block"
          rows="2"
          maxlength="1000"
          placeholder="gambling, example.com"
        /><FieldDescription
          >Words and sites, with commas between them. This server takes them out before your AI or this page gets
          them.</FieldDescription
        ></Field
      >
      <label class="flex items-start gap-3"
        ><Checkbox v-model="find" class="mt-1" /><span class="min-w-0"
          >Look for new sites every week<span class="block text-sm text-muted-foreground"
            >Your AI turns these subjects into search words, and this server searches for them at Feedly, which then
            sees those words and your server's address. It tests what it finds, your AI says what fits, and you decide
            what to add.</span
          ></span
        ></label
      >
      <ModelSelect id="news-model" :chosen="worker" @choose="worker = $event" />
      <p class="text-sm text-muted-foreground">
        Warnings about things you use, such as a security problem in Nextcloud, are found without the AI. What the AI
        may and may not do is under Settings.
      </p>
    </form>
    <template #footer
      ><Button type="submit" form="taste">Save</Button
      ><Button type="button" variant="secondary" @click="emit('close')">Cancel</Button></template
    >
  </AppDialog>
</template>
