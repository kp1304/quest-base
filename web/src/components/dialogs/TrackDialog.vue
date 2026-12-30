<script setup lang="ts">
// Phones that report where they are, through the free OwnTracks app.
import { onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { Tracker } from '@/lib/day'
import { bounds } from '@/lib/day'
import { clock, today } from '@/lib/model'
import { fail } from '@/lib/store'
import { closeDialog, confirm } from '@/lib/ui'

const list = ref<Tracker[]>(), name = ref(''), error = ref(''), address = ref(''), who = ref('')
const load = () => api({ op: 'day', day: today(), ...bounds(today()) }).then(j => list.value = j.trackers, fail)
onMounted(load)
const link = async (t?: Tracker) => {
  error.value = ''
  if (!t && !name.value.trim()) return void (error.value = 'Give the phone a name first.')
  try {
    const j = await api({ op: 'track_key', id: t?.id, name: name.value })
    who.value = t?.name || name.value.trim(); list.value = j.trackers; name.value = ''
    address.value = `${location.origin}${location.pathname.replace(/[^/]*$/, '')}agent.php?do=where&key=${j.key}`
  }
  catch (x) { fail(x) }
}
const send = (op: string, t: Tracker, more = {}) => api({ op, id: t.id, ...more }).then(j => list.value = j, fail)
const remove = async (t: Tracker) => { if (await confirm({ title: `Delete ${t.name}?`, text: `Its ${t.points} saved places are removed for good. To only stop it, press Pause.`, yes: 'Delete everything', danger: true })) send('track_delete', t) }
</script>

<template>
  <AppDialog open :title="address ? `Set up ${who}` : 'Phones that report where they are'" :description="address ? 'Do this on the phone. Open this page there too, so you can copy.' : 'They use OwnTracks, a free app. It sends its position here and to nobody else, and only after you moved a fair bit, so it is light on the battery.'" @close="closeDialog">
    <template v-if="address">
      <ol class="grid list-decimal gap-3 pl-5">
        <li>Install <b>OwnTracks</b> from the App Store or Play Store, open it, and allow notifications if it asks.</li>
        <li>Open its settings. On iPhone, press the <b>i</b> at the top left, then <b>Settings</b>. On Android, open the menu, then <b>Preferences</b> and <b>Connection</b>.</li>
        <li>Set <b>Mode</b> to <b>HTTP</b>.</li>
        <li>Paste this as the <b>URL</b> (on Android it can be called <b>Host</b>).<CopyField class="mt-2" label="Address, shown only now" :text="address" :rows="3" /></li>
        <li>Allow its location <b>Always</b>. On iPhone: the Settings app, Privacy, Location Services, OwnTracks, <b>Always</b>, with <b>Precise Location</b> on. This is asked once.</li>
        <li>Keep the mode on the map screen on <b>Significant</b>. <b>Move</b> is more exact, but uses a lot of battery.</li>
        <li>Press the send button on the map once. The first place shows up here within a minute.</li>
      </ol>
      <p class="text-sm text-muted-foreground">Treat the address like a password. It can only add places, never read them.</p>
    </template>
    <template v-else>
      <div v-if="list?.length" class="grid gap-2">
        <Item v-for="t in list" :key="t.id" variant="outline" size="sm">
          <ItemContent><ItemTitle class="flex-wrap text-base">{{ t.name }}<Badge :variant="!t.linked || t.paused ? 'warning' : t.seen ? 'success' : 'secondary'">{{ !t.linked ? 'Disconnected' : t.paused ? 'Paused' : t.seen ? 'Reporting' : 'Waiting' }}</Badge></ItemTitle><ItemDescription>{{ t.points }} places saved{{ t.seen ? `, last on ${clock(t.seen)}` : '' }}</ItemDescription></ItemContent>
          <ItemActions class="flex-wrap">
            <Button v-if="t.linked" size="sm" variant="secondary" @click="send('track_pause', t, { on: !t.paused })">{{ t.paused ? 'Resume' : 'Pause' }}</Button>
            <Button size="sm" variant="ghost" @click="link(t)">New address</Button>
            <Button size="sm" variant="ghost" :aria-label="`Delete ${t.name}`" @click="remove(t)">Delete</Button>
          </ItemActions>
        </Item>
      </div>
      <form id="track" class="grid gap-2" novalidate @submit.prevent="link()">
        <Field class="gap-1.5" :data-invalid="!!error || undefined"><FieldLabel for="track-name">Add a phone</FieldLabel><Input id="track-name" v-model="name" placeholder="My iPhone" autocomplete="off" :aria-invalid="!!error || undefined" /><FieldError v-if="error">{{ error }}</FieldError></Field>
      </form>
    </template>
    <template #footer>
      <Button v-if="address" type="button" @click="address = '', load()">Done</Button>
      <template v-else><Button type="submit" form="track">Add it</Button><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
    </template>
  </AppDialog>
</template>
