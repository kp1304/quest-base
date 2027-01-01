// Adding, viewing and editing are one component. Compare them here: the fields never move.
import type { Meta, StoryObj } from '@storybook/vue3-vite'
import { ref } from 'vue'
import DataField from '@/components/DataField.vue'
import ReviewDialog from '@/components/dialogs/ReviewDialog.vue'
import SshDialog from '@/components/dialogs/SshDialog.vue'
import TermuxDialog from '@/components/dialogs/TermuxDialog.vue'
import RecordPanel from '@/components/RecordPanel.vue'
import type { FieldDef } from '@/lib/fields'
import { FIELDS, getField } from '@/lib/fields'
import { readAnswer } from '@/lib/ai'
import { today } from '@/lib/model'
import { newItem, openItem } from '@/lib/route'
import { app } from '@/lib/store'
import { ui } from '@/lib/ui'

export default { title: 'Panel' } satisfies Meta
const panel = (open: () => void): StoryObj => ({
  render: () => ({
    components: { RecordPanel },
    setup: () => {
      open()
      return {}
    },
    template: '<RecordPanel />',
  }),
})

export const Fields: StoryObj = {
  render: () => ({
    components: { DataField },
    setup: () => {
      const v = ref(JSON.parse(JSON.stringify(app.items.main)))
      return { v, fields: FIELDS.quest as FieldDef[], getField }
    },
    template: `<div class="grid gap-5 md:grid-cols-2"><div v-for="editing in [false, true]" class="grid content-start gap-4 rounded-lg bg-card p-5 sm:grid-cols-2"><DataField v-for="f in fields" :key="f.key" :field="f" :editing="editing" :model-value="getField(v, f.key)" @update:model-value="v[f.key] = $event" /></div></div>`,
  }),
}
export const Add = panel(() => newItem('quest'))
export const View = panel(() => openItem('main'))
export const Edit = panel(() => openItem('main', 'edit'))
export const ViewGear = panel(() => openItem('pc'))
export const Review: StoryObj = {
  render: () => ({
    components: { ReviewDialog },
    setup: () => {
      app.review = {
        id: -1,
        label: 'Bought a Deco X50 yesterday, 2 years warranty',
        ...readAnswer(
          {
            reply: 'I filled in the router and its warranty.',
            actions: [
              {
                op: 'add',
                id: 'n1',
                type: 'asset',
                fields: { name: 'Deco X50', kind: 'network', bought: today(), warranty: { amount: 2, unit: 'year' } },
              },
              {
                op: 'add',
                type: 'upkeep',
                fields: {
                  name: 'Clean the vents',
                  every: { amount: 2, unit: 'week' },
                  in: { amount: 2, unit: 'week' },
                },
              },
              { op: 'complete', id: 'late' },
            ],
          },
          app.items,
        ),
      }
      return {}
    },
    template: '<ReviewDialog />',
  }),
}
export const SshSetup: StoryObj = { render: () => ({ components: { SshDialog }, template: '<SshDialog />' }) }
export const PhoneScan: StoryObj = {
  render: () => ({
    components: { TermuxDialog },
    setup: () => {
      ui.arg = 'phone'
      return {}
    },
    template: '<TermuxDialog />',
  }),
}
