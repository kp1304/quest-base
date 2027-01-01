<script setup lang="ts">
// How to put your own calendar on each kind of device. Nothing here is saved.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { calendar } from '@/lib/calendar'
import { closeDialog } from '@/lib/ui'

const SYSTEMS = ['iPhone', 'Mac', 'Android', 'Ubuntu', 'Windows']
const agent = navigator.userAgent
const on = ref(
  /iPhone|iPad/.test(agent)
    ? 'iPhone'
    : /Android/.test(agent)
      ? 'Android'
      : /Mac/.test(agent)
        ? 'Mac'
        : /Windows/.test(agent)
          ? 'Windows'
          : 'Ubuntu',
)
const base = computed(() => calendar.base)
const host = computed(() => base.value.replace(/^https?:\/\//, ''))
const passwords = computed(() => `${base.value}/index.php/settings/user/security`)
const principal = computed(() => `${base.value}/remote.php/dav/principals/users/${encodeURIComponent(calendar.user)}/`)
</script>

<template>
  <AppDialog
    open
    title="Your calendar on every device"
    description="All of them use the calendars in your Nextcloud. What you add or change on one shows up on the others, and here."
    @close="closeDialog"
  >
    <div class="flex flex-wrap gap-2" role="group" aria-label="Device">
      <Button
        v-for="s in SYSTEMS"
        :key="s"
        type="button"
        size="sm"
        :variant="s === on ? 'default' : 'secondary'"
        :aria-pressed="s === on"
        @click="on = s"
        >{{ s }}</Button
      >
    </div>
    <p v-if="!base.startsWith('https://')" class="text-warning">
      Quest base reaches your Nextcloud at {{ base }}, which your other devices may not be able to use. Put the https
      address of your Nextcloud in its place below.
    </p>
    <ol class="grid list-decimal gap-3 pl-5 wrap-anywhere">
      <li v-if="on !== 'Android'">
        Make a password for this device only: open
        <a :href="passwords" target="_blank" rel="noopener noreferrer" class="underline">Security in Nextcloud</a>, type
        a name such as “{{ on }}” at the bottom, and press <b>Create new app password</b>. Your normal password does not
        work when you sign in with a code.
      </li>
      <template v-if="on === 'iPhone'">
        <li>
          Open <b>Settings</b>, <b>Apps</b>, <b>Calendar</b>, <b>Calendar Accounts</b>, <b>Add Account</b>,
          <b>Other</b>, <b>Add CalDAV Account</b>.
        </li>
        <li>
          Fill in the server and user name, and the password you just made.<CopyField
            class="mt-2"
            label="Server"
            :text="host"
          /><CopyField class="mt-2" label="User name" :text="calendar.user" />
        </li>
        <li>
          If it cannot connect, open <b>Advanced Settings</b> and use this address as the server.<CopyField
            class="mt-2"
            label="Full address"
            :text="principal"
          />
        </li>
        <li>
          New events go to the calendar under <b>Settings</b>, <b>Apps</b>, <b>Calendar</b>, <b>Default Calendar</b>.
          Choose one from Nextcloud there.
        </li>
      </template>
      <template v-else-if="on === 'Mac'">
        <li>
          Open <b>System Settings</b>, <b>Internet Accounts</b>, <b>Add Account</b>, <b>Add Other Account</b>,
          <b>CalDAV account</b>.
        </li>
        <li>
          Choose <b>Manual</b>, and fill in these with the password you just made.<CopyField
            class="mt-2"
            label="Server address"
            :text="base"
          /><CopyField class="mt-2" label="User name" :text="calendar.user" />
        </li>
        <li>In the Calendar app, choose a Nextcloud calendar as the <b>Default Calendar</b> in its settings.</li>
      </template>
      <template v-else-if="on === 'Android'">
        <li>
          Install
          <a
            href="https://f-droid.org/packages/at.bitfire.davdroid/"
            target="_blank"
            rel="noopener noreferrer"
            class="underline"
            >DAVx⁵ from F-Droid</a
          >. It is free there. If you already use it for contacts, skip to step 4.
        </li>
        <li>
          Press <b>+</b>, choose <b>Nextcloud</b>, and paste this address.<CopyField
            class="mt-2"
            label="Address"
            :text="base"
          />
        </li>
        <li>Sign in, and press <b>Grant access</b>.</li>
        <li>
          Open the account in DAVx⁵, go to <b>CalDAV</b>, and turn on your calendars. Let it use the calendar when
          Android asks.
        </li>
        <li>They show up in the calendar app you already have. Choose a Nextcloud calendar when you add an event.</li>
      </template>
      <template v-else-if="on === 'Ubuntu'">
        <li>Open <b>Settings</b>, <b>Online Accounts</b>, <b>Nextcloud</b>.</li>
        <li>
          Fill in these with the password you just made, and leave <b>Calendar</b> on.<CopyField
            class="mt-2"
            label="Server"
            :text="base"
          /><CopyField class="mt-2" label="User name" :text="calendar.user" />
        </li>
        <li>Your events are in the <b>Calendar</b> app, and under the clock at the top.</li>
      </template>
      <template v-else>
        <li>
          Install
          <a href="https://www.thunderbird.net" target="_blank" rel="noopener noreferrer" class="underline"
            >Thunderbird</a
          >. It is free. The Outlook that comes with Windows cannot use a calendar like this.
        </li>
        <li>Open its calendar, and press <b>New Calendar</b>, <b>On the Network</b>.</li>
        <li>
          Fill in these, press <b>Find Calendars</b>, give the password you just made, and press
          <b>Subscribe</b>.<CopyField class="mt-2" label="User name" :text="calendar.user" /><CopyField
            class="mt-2"
            label="Location"
            :text="base"
          />
        </li>
      </template>
    </ol>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
