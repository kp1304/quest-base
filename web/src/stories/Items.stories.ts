import type { Meta, StoryObj } from '@storybook/vue3-vite'
import QuestCard from '@/components/QuestCard.vue'
import DriveCard from '@/components/DriveCard.vue'
import EmptyState from '@/components/EmptyState.vue'
import GearCard from '@/components/GearCard.vue'
import ItemRow from '@/components/ItemRow.vue'
import PartCard from '@/components/PartCard.vue'
import Section from '@/components/Section.vue'
import Shelf from '@/components/Shelf.vue'
import type { Drive } from '@/lib/drives'
import { LOOKS } from '@/lib/drives'
import { partsOf } from '@/lib/hardware'
import { app, gear, quests } from '@/lib/store'

export default { title: 'Items' } satisfies Meta
const row = (id: string) => ({ id, ...app.items[id] })

export const Rows: StoryObj = {
  render: () => ({
    components: { ItemRow, Section },
    setup: () => ({ row }),
    template: `<div class="grid max-w-xl gap-5"><Section title="With a tick"><div class="divided"><ItemRow v-for="i in ['late', 'soon', 'ask', 'main', 'side']" :item="row(i)" tick /></div></Section><Section title="With a picture"><div class="divided"><ItemRow v-for="i in ['cloud', 'cron', 'dom', 'lic']" :item="row(i)" picture /></div></Section><Section title="Not a task: a button when it needs you"><div class="divided"><ItemRow v-for="i in ['rent', 'dom', 'lic']" :item="row(i)" tick picture /></div></Section></div>`,
  }),
}
export const GearCards: StoryObj = {
  render: () => ({
    components: { GearCard },
    setup: () => ({ gear }),
    template: `<div class="grid grid-cols-[repeat(auto-fill,minmax(15rem,1fr))] gap-4"><GearCard v-for="g in gear" :item="g" /></div>`,
  }),
}
export const Shelves: StoryObj = {
  render: () => ({
    components: { Shelf },
    setup: () => ({ gear }),
    template: `<div class="rounded-2xl bg-hero p-5"><Shelf title="Everything" :items="gear" /></div>`,
  }),
}
export const Parts: StoryObj = {
  render: () => ({
    components: { PartCard },
    setup: () => ({ parts: partsOf(app.items.pc) }),
    template: `<div class="grid grid-cols-2 gap-3 md:grid-cols-4"><PartCard v-for="p in parts" :part="p" /></div>`,
  }),
}
export const MainQuest: StoryObj = {
  render: () => ({
    components: { QuestCard },
    setup: () => ({ quests }),
    template: `<QuestCard :quest="quests.find(q => q.line === 'main')" />`,
  }),
}
const drive = (look: string): Drive => ({
  id: look,
  name: `Example ${LOOKS[look] || 'disk'}`,
  kind:
    look === 'flash'
      ? 'flash'
      : look === 'nas'
        ? 'nas'
        : ['', 'nvme', 'ssd', 'hdd'].includes(look)
          ? 'internal'
          : 'cloud',
  media: look,
  look: '',
  place: '',
  area: '',
  offsite: false,
  host: 'example',
  mount: 'D:\\',
  rel: '',
  listing: 1,
  files: 1200,
  bytes: 5e10,
  total: 1e12,
  free: 5e11,
  seen_at: 1767200000,
  listed_at: 1767200000,
  here: true,
  health: null,
})
export const Drives: StoryObj = {
  render: () => ({
    components: { DriveCard },
    setup: () => ({ list: [...Object.keys(LOOKS), ''].map(drive) }),
    template: `<div class="fluid-grid gap-4 [--min:19rem]"><DriveCard v-for="d in list" :drive="d" on /></div>`,
  }),
}
export const Empty: StoryObj = {
  render: () => ({
    components: { EmptyState },
    template: `<EmptyState art="cron" title="No upkeep yet" text="Add renewals, warranties and maintenance, and see them here in time." />`,
  }),
}
