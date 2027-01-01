<script setup lang="ts">
// Turns notifications on or off for the device you are looking at.
import { BellRing } from '@lucide/vue'
import { onMounted, ref } from 'vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { NUDGE_TEXT } from '@/lib/model'
import type { PushState } from '@/lib/push'
import { canPush, keepPush, needsHome, pushOff, pushOn, pushState, pushTest } from '@/lib/push'
import { fail, say } from '@/lib/store'

const state = ref<PushState>()
const busy = ref(false)
const can = canPush()
onMounted(() => {
  if (can)
    keepPush()
      .then(pushState)
      .then(s => {
        state.value = s
      }, fail)
})
const run = async (what: () => Promise<PushState>, message: string) => {
  busy.value = true
  try {
    state.value = await what()
    say(message)
  } catch (x) {
    fail(x)
    await pushState().then(
      s => {
        state.value = s
      },
      () => {},
    )
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <Section
    title="Notifications"
    :description="`This device tells you ${NUDGE_TEXT} before something runs out, also when Quest base is closed.`"
  >
    <template v-if="state" #action
      ><Badge :variant="state.on ? 'success' : 'secondary'">{{ state.on ? 'On' : 'Off' }}</Badge></template
    >
    <div class="grid gap-3 px-2">
      <p v-if="needsHome()">
        On an iPhone or iPad this only works from the home screen. In Safari, press Share, then Add to Home Screen. Open
        Quest base from there, and turn it on here.
      </p>
      <p v-else-if="!can">This browser cannot show notifications.</p>
      <template v-else-if="state">
        <p v-if="state.error" class="text-warning wrap-anywhere">The last one did not arrive: {{ state.error }}.</p>
        <div class="flex flex-wrap gap-2">
          <Button
            v-if="!state.on"
            :disabled="busy"
            @click="run(() => pushOn(state!.key), 'This device now gets notifications.')"
            ><BellRing />Turn on here</Button
          >
          <template v-else
            ><Button variant="secondary" :disabled="busy" @click="run(pushTest, 'Sent. It should appear in a moment.')"
              ><BellRing />Send a test</Button
            ><Button variant="ghost" :disabled="busy" @click="run(pushOff, 'This device no longer gets notifications.')"
              >Turn off here</Button
            ></template
          >
        </div>
        <p class="text-sm text-muted-foreground">
          Between 8 in the morning and 9 in the evening. The name of what runs out can show on your lock screen. Signing
          a device out also stops its notifications.
        </p>
      </template>
    </div>
  </Section>
</template>
