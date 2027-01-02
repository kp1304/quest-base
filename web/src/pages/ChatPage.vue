<script setup lang="ts">
// Talking with the AI on one of your own computers. The conversation itself is in lib/chat.ts.
import { Plus, RotateCcw, SendHorizontal, Square } from '@lucide/vue'
import { computed, nextTick, onMounted, ref, watch } from 'vue'
import EmptyState from '@/components/EmptyState.vue'
import PageHeader from '@/components/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import { askAgain, chatHere, newChat, sendChat, stopChat } from '@/lib/chat'
import { app, chooseModel } from '@/lib/store'

const chat = computed(chatHere)
const text = ref('')
const end = ref<HTMLElement>()
const host = computed(() => app.helpers.find(h => h.host === app.model.split('|')[0]))
const status = computed(() =>
  !host.value?.online
    ? `${host.value?.host || 'That computer'} is offline. It answers when it is back.`
    : host.value.hold === 'game'
      ? `You are playing on ${host.value.host}, so it waits.`
      : host.value.hold === 'hot'
        ? `${host.value.host} is cooling down, so it waits.`
        : 'Thinking…',
)
const down = () => nextTick(() => end.value?.scrollIntoView({ block: 'end' }))
onMounted(() => chat.value.messages.length && down())
watch(() => [chat.value.messages.length, chat.value.waiting, chat.value.error], down)
const send = () => {
  const t = text.value.trim()
  if (!t || chat.value.waiting || !app.model) return
  text.value = ''
  sendChat(t)
}
// Enter sends with a keyboard. On a touch screen it makes a new line, and the button sends.
const touch = matchMedia('(pointer: coarse)').matches
const enter = (e: KeyboardEvent) => {
  if (e.shiftKey || e.isComposing || touch) return
  e.preventDefault()
  send()
}
</script>

<template>
  <div class="mx-auto grid w-full max-w-4xl gap-5">
    <PageHeader title="Chat">
      <Button v-if="chat.messages.length" variant="secondary" @click="newChat"><Plus />New chat</Button>
    </PageHeader>
    <EmptyState
      v-if="app.mode !== 'server'"
      art="server"
      title="Chat needs your own server"
      text="It talks to the AI on your own computer through Quest base on your server."
    />
    <template v-else>
      <EmptyState
        v-if="!chat.messages.length"
        art="server"
        title="Ask your own AI"
        text="It runs on your computer, cannot look things up, and can be wrong. This chat is gone when you reload the page."
      />
      <div v-else class="grid gap-3" role="log" aria-label="Conversation">
        <div
          v-for="(m, i) in chat.messages"
          :key="i"
          class="max-w-[85%] rounded-lg px-4 py-3 whitespace-pre-wrap wrap-anywhere"
          :class="
            m.role === 'user' ? 'justify-self-end bg-primary text-primary-foreground' : 'justify-self-start bg-card'
          "
        >
          <span class="sr-only">{{ m.role === 'user' ? 'You: ' : 'AI: ' }}</span>{{ m.content }}
        </div>
        <p v-if="chat.waiting" class="px-4 text-muted-foreground" role="status">{{ status }}</p>
        <div v-if="chat.error" class="flex flex-wrap items-center gap-3 px-4" role="alert">
          <p class="text-warning wrap-anywhere">{{ chat.error }}</p>
          <Button size="sm" variant="secondary" @click="askAgain"><RotateCcw />Try again</Button>
        </div>
      </div>
      <form class="grid gap-3" @submit.prevent="send">
        <Textarea
          v-model="text"
          rows="3"
          class="max-h-60"
          aria-label="Your message"
          placeholder="Type a message"
          @keydown.enter="enter"
        />
        <div class="flex flex-wrap items-center justify-between gap-3">
          <NativeSelect
            :model-value="app.model"
            aria-label="AI model"
            :disabled="!app.models.length"
            @update:model-value="chooseModel(String($event || ''))"
          >
            <option v-if="!app.models.length" value="">{{ app.noModel }}</option>
            <optgroup v-for="g in app.models" :key="g.label" :label="g.label">
              <option v-for="m in g.models" :key="m.value" :value="m.value">{{ m.name }}</option>
            </optgroup>
          </NativeSelect>
          <Button v-if="chat.waiting" type="button" variant="secondary" @click="stopChat"><Square />Stop</Button>
          <Button v-else type="submit" :disabled="!text.trim() || !app.model"><SendHorizontal />Send</Button>
        </div>
      </form>
      <div ref="end" class="scroll-mb-28" />
    </template>
  </div>
</template>
