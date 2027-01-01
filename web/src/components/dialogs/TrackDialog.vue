<script setup lang="ts">
// Phones that report where they are, through the free OwnTracks app.
import { computed, onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import StoreLink from '@/components/StoreLink.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import type { Tracker } from '@/lib/day'
import { bounds } from '@/lib/day'
import { clock, isMobile, today } from '@/lib/model'
import { SERVER } from '@/lib/route'
import { fail, gear as all, isHere, trackerHere } from '@/lib/store'
import { closeDialog, confirm, openDialog } from '@/lib/ui'

const gear = computed(() => all.value.filter(isHere))
const list = ref<Tracker[]>()
const address = ref('')
const who = ref('')
const shown = computed(() => list.value?.filter(trackerHere))
const load = () => api({ op: 'day', day: today(), ...bounds(today()) }).then(j => (list.value = j.trackers), fail)
onMounted(load)
// Phones in Gear that do not report yet.
const rest = computed(() =>
  list.value ? gear.value.filter(g => isMobile(g) && !list.value!.some(t => t.asset === g.id)) : [],
)
const link = async (x: { name: string; id?: string; asset?: string }) => {
  try {
    const j = await api({ op: 'track_key', id: x.id, asset: x.asset })
    who.value = x.name
    list.value = j.trackers
    address.value = `${SERVER}/agent.php?do=where&key=${j.key}`
  } catch (e) {
    fail(e)
  }
}
const send = (op: string, t: Tracker, more = {}) => api({ op, id: t.id, ...more }).then(j => (list.value = j), fail)
const remove = async (t: Tracker) => {
  if (
    await confirm({
      title: `Delete ${t.name}?`,
      text: `Its ${t.points} saved places are removed for good. To only stop it, press Pause.`,
      yes: 'Delete everything',
      danger: true,
    })
  )
    send('track_delete', t)
}
</script>

<template>
  <AppDialog
    open
    :title="address ? `Set up ${who}` : 'Phones that report where they are'"
    :description="
      address
        ? 'Do this on the phone. Open this page there too, so you can copy.'
        : 'They use OwnTracks, a free app. It sends its position here and to nobody else, and only after you moved a fair bit, so it is light on the battery.'
    "
    @close="closeDialog"
  >
    <template v-if="address">
      <ol class="grid list-decimal gap-3 pl-5">
        <li>
          On the phone, install <b>OwnTracks</b>, open it, and allow notifications if it asks.
          <div class="mt-2 flex flex-wrap gap-3">
            <StoreLink
              href="https://apps.apple.com/app/id692424691"
              icon="apple"
              note="iPhone, from the"
              store="App Store"
            /><StoreLink
              href="https://play.google.com/store/apps/details?id=org.owntracks.android"
              icon="play"
              note="Android, from"
              store="Google Play"
            />
          </div>
        </li>
        <li>
          Open its settings. On iPhone, press the <b>i</b> at the top left, then <b>Settings</b>. On Android, open the
          menu, then <b>Preferences</b> and <b>Connection</b>.
        </li>
        <li>Set <b>Mode</b> to <b>HTTP</b>.</li>
        <li>
          Paste this as the <b>URL</b> (on Android it can be called <b>Host</b>).<CopyField
            class="mt-2"
            label="Address, shown only now"
            :text="address"
          />
        </li>
        <li>
          Allow its location <b>Always</b>. On iPhone: the Settings app, Privacy, Location Services, OwnTracks,
          <b>Always</b>, with <b>Precise Location</b> on. This is asked once.
        </li>
        <li>
          Keep the mode on the map screen on <b>Significant</b>. <b>Move</b> is more exact, but uses a lot of battery.
        </li>
        <li>Press the send button on the map once. The first place shows up here within a minute.</li>
      </ol>
      <p class="text-sm text-muted-foreground">
        Treat the address like a password. It can only add places, never read them.
      </p>
    </template>
    <template v-else>
      <div v-if="shown?.length || rest.length" class="grid gap-2">
        <Item v-for="t in shown" :key="t.id" variant="outline" size="sm">
          <ItemContent
            ><ItemTitle class="flex-wrap text-base"
              >{{ t.name
              }}<Badge :variant="!t.linked || t.paused ? 'warning' : t.seen ? 'success' : 'secondary'">{{
                !t.linked ? 'Disconnected' : t.paused ? 'Paused' : t.seen ? 'Reporting' : 'Waiting'
              }}</Badge></ItemTitle
            ><ItemDescription
              >{{ t.points }} places saved{{ t.seen ? `, last on ${clock(t.seen)}` : '' }}</ItemDescription
            >
            <NativeSelect
              v-if="!t.asset && rest.length"
              :model-value="''"
              :aria-label="`Which phone in Gear is ${t.name}?`"
              class="mt-1"
              @update:model-value="$event && send('track_link', t, { asset: $event })"
              ><option value="">Which phone in Gear is this?</option>
              <option v-for="g in rest" :key="g.id" :value="g.id">{{ g.name }}</option></NativeSelect
            >
          </ItemContent>
          <ItemActions class="flex-wrap">
            <Button v-if="t.linked" size="sm" variant="secondary" @click="send('track_pause', t, { on: !t.paused })">{{
              t.paused ? 'Resume' : 'Pause'
            }}</Button>
            <Button size="sm" variant="ghost" @click="link(t)">New address</Button>
            <Button size="sm" variant="ghost" :aria-label="`Delete ${t.name}`" @click="remove(t)">Delete</Button>
          </ItemActions>
        </Item>
        <Item v-for="g in rest" :key="g.id" variant="outline" size="sm">
          <ItemContent
            ><ItemTitle class="text-base">{{ g.name }}</ItemTitle
            ><ItemDescription>From your Gear, not reporting yet</ItemDescription></ItemContent
          >
          <ItemActions
            ><Button size="sm" :aria-label="`Set up ${g.name}`" @click="link({ name: g.name, asset: g.id })"
              >Set up</Button
            ></ItemActions
          >
        </Item>
      </div>
      <p v-else-if="list">There is no phone in your Gear yet. Add it there first, then it shows up here.</p>
    </template>
    <template #footer>
      <Button v-if="address" type="button" @click="((address = ''), load())">Done</Button>
      <template v-else
        ><Button v-if="shown && !shown.length && !rest.length" type="button" @click="openDialog('phone')"
          >Add a phone to Gear</Button
        ><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template
      >
    </template>
  </AppDialog>
</template>
