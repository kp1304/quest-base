<script setup lang="ts">
// The one way in for anything new: say it, or pick a form.
import { Loader2, Monitor, ScanLine, Sparkles } from '@lucide/vue'
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import Art from '@/components/Art.vue'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import { newItem } from '@/lib/route'
import { app, chooseModel, tellAi } from '@/lib/store'
import { closeDialog, openDialog, ui } from '@/lib/ui'

const text = ref(sessionStorage.getItem('draft') || '')
const FORMS: [string, string, string][] = [
  ['quest', 'Quest', 'quest'],
  ['upkeep', 'Reminder', 'cron'],
  ['asset', 'Gear', 'desktop'],
  ['phone', 'Phone', 'phone'],
  ['license', 'Licence', 'license'],
  ['domain', 'Domain', 'domain'],
  ['service', 'Service', 'container'],
  ['key', 'SSH key', 'system'],
]
const pick = (t: string) => {
  closeDialog()
  t === 'phone' ? openDialog('phone') : ['license', 'domain'].includes(t) ? newItem('asset', { kind: t }) : newItem(t)
}
const keep = () => {
  try {
    sessionStorage.setItem('draft', text.value)
  } catch {}
}
const send = async () => {
  const t = text.value.trim()
  if (!t || app.busy) return
  if (await tellAi(t)) {
    text.value = ''
    keep()
    if (ui.dialog === 'add') closeDialog()
  }
}
const enter = (e: KeyboardEvent) => {
  if (!e.shiftKey && !e.isComposing) {
    e.preventDefault()
    send()
  }
}
</script>

<template>
  <AppDialog open title="Add something" @close="closeDialog">
    <form class="grid gap-3" @submit.prevent="send">
      <Label for="say">Just say it, the AI fills it in, and you check it</Label>
      <Textarea
        id="say"
        v-model="text"
        rows="3"
        placeholder="Bought a mouse today, warranty 2 years. Remind me to renew the domain on 14 March."
        enterkeyhint="send"
        @update:model-value="keep"
        @keydown.enter="enter"
      />
      <div class="flex flex-wrap items-center gap-2">
        <div v-if="app.mode !== 'claude'" class="w-60 max-w-full">
          <NativeSelect
            :model-value="app.model"
            aria-label="AI model"
            :disabled="!app.models.length"
            @update:model-value="chooseModel(String($event))"
          >
            <option v-if="!app.models.length" value="">{{ app.noModel }}</option>
            <optgroup v-for="g in app.models" :key="g.label" :label="g.label">
              <option v-for="m in g.models" :key="m.value" :value="m.value">{{ m.name }}</option>
            </optgroup>
          </NativeSelect>
        </div>
        <Button type="submit" :disabled="app.busy"
          ><component :is="app.busy ? Loader2 : Sparkles" :class="app.busy && 'animate-spin'" />{{
            app.busy ? 'Sorting…' : 'File it for me'
          }}</Button
        >
      </div>
    </form>
    <section class="grid gap-2 border-t pt-4">
      <h3 class="text-sm font-medium">Or fill it in yourself</h3>
      <div class="grid grid-cols-4 gap-2">
        <Button
          v-for="[t, l, a] in FORMS"
          :key="t"
          type="button"
          variant="secondary"
          class="h-auto flex-col gap-1 px-1 py-3 pointer-coarse:h-auto"
          @click="pick(t)"
          ><Art :name="a" class="size-12" />{{ l }}</Button
        >
      </div>
    </section>
    <section class="flex flex-wrap gap-2 border-t pt-4">
      <Button v-if="app.mode === 'server'" type="button" variant="outline" @click="openDialog('computer')"
        ><Monitor />Connect a computer</Button
      >
      <Button type="button" variant="outline" @click="openDialog('scan')"><ScanLine />Import a scan</Button>
    </section>
  </AppDialog>
</template>
