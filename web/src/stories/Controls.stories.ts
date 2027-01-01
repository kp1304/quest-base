import type { Meta, StoryObj } from '@storybook/vue3-vite'
import { Plus } from '@lucide/vue'
import { ref } from 'vue'
import CopyField from '@/components/CopyField.vue'
import DayCalendar from '@/components/DayCalendar.vue'
import DoneButton from '@/components/DoneButton.vue'
import FilterBar from '@/components/FilterBar.vue'
import Meter from '@/components/Meter.vue'
import StoreLink from '@/components/StoreLink.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { daysIn } from '@/lib/day'

export default { title: 'Controls' } satisfies Meta

export const Buttons: StoryObj = {
  render: () => ({
    components: { Button, Plus },
    template: `<div class="flex flex-wrap gap-3"><Button><Plus />Main action</Button><Button variant="secondary">Other action</Button><Button variant="outline">Outline</Button><Button variant="ghost">Quiet</Button><Button variant="destructive">Delete</Button><Button disabled>Busy</Button><Button size="sm">Small</Button></div>`,
  }),
}
export const Badges: StoryObj = {
  render: () => ({
    components: { Badge },
    template: `<div class="flex flex-wrap gap-3 rounded-lg bg-card p-4"><Badge variant="success">Running</Badge><Badge variant="warning">In 4 days</Badge><Badge variant="destructive">2 days late</Badge><Badge variant="secondary">Set a date</Badge></div>`,
  }),
}
export const Filter: StoryObj = {
  render: () => ({
    components: { FilterBar },
    setup: () => ({ filter: ref('all'), search: ref('') }),
    template: `<FilterBar v-model:filter="filter" v-model:search="search" :options="[['all', 'All'], ['main', 'Main'], ['side', 'Side']]" />`,
  }),
}
export const Done: StoryObj = {
  render: () => ({
    components: { DoneButton },
    setup: () => ({ done: ref(false) }),
    template: `<div class="flex rounded-lg bg-card p-4"><DoneButton :done="done" label="Complete" @click="done = !done" /><DoneButton done label="Reopen" /></div>`,
  }),
}
export const Meters: StoryObj = {
  render: () => ({
    components: { Meter },
    template: `<div class="grid max-w-md gap-4 rounded-lg bg-card p-4"><Meter :value="60" :segments="5" label="Steps done" /><Meter :value="45" tone="shelf" label="Disk used" /><Meter :value="94" tone="destructive" label="Disk nearly full" /></div>`,
  }),
}
export const Copy: StoryObj = {
  render: () => ({
    components: { CopyField },
    template: `<CopyField label="Address" text="https://quest.example.com" class="max-w-md" />`,
  }),
}
export const Stores: StoryObj = {
  render: () => ({
    components: { StoreLink },
    template: `<div class="flex flex-wrap gap-3"><StoreLink href="#" icon="apple" note="iPhone, from the" store="App Store" /><StoreLink href="#" icon="play" note="Android, from" store="Google Play" /><StoreLink href="#" icon="browser" note="Brave, Chrome or Edge" store="Chrome Web Store" /><StoreLink href="#" icon="download" note="Download" store="ActivityWatch" /></div>`,
  }),
}
export const Calendar: StoryObj = {
  render: () => ({
    components: { DayCalendar },
    setup: () => ({
      day: ref('2027-03-17'),
      month: ref('2027-03'),
      days: daysIn('2027-03').map((day, i) => ({
        day,
        seconds: i % 7 < 5 && i < 17 ? 24000 + i * 300 : 0,
        out: i % 3 === 0 && i < 17,
        hours:
          i % 7 < 5 && i < 17
            ? Array.from({ length: 24 }, (_, h) =>
                h > 8 && h < 17
                  ? { kind: 'work', seconds: 3000 }
                  : h > 19 && h < 22
                    ? { kind: 'play', seconds: 1800 }
                    : null,
              )
            : [],
      })),
    }),
    template: `<div class="max-w-md rounded-lg bg-card p-4"><DayCalendar v-model:day="day" v-model:month="month" :days="days" first="2027-01-04" last="2027-03-17" /></div>`,
  }),
}
