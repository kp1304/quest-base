// Adding, viewing and editing are one component. Compare them here: the fields never move.
import type { Meta, StoryObj } from '@storybook/vue3-vite'
import { ref } from 'vue'
import DataField from '@/components/DataField.vue'
import SshDialog from '@/components/dialogs/SshDialog.vue'
import RecordPanel from '@/components/RecordPanel.vue'
import type { FieldDef } from '@/lib/fields'
import { FIELDS, getField } from '@/lib/fields'
import { newItem, openItem } from '@/lib/route'
import { app, HELPER_VERSION } from '@/lib/store'

export default { title: 'Panel' } satisfies Meta
const panel = (open: () => void): StoryObj => ({ render: () => ({ components: { RecordPanel }, setup: () => { open(); return {} }, template: '<RecordPanel />' }) })

export const Fields: StoryObj = {
  render: () => ({
    components: { DataField },
    setup: () => { const v = ref(JSON.parse(JSON.stringify(app.items.main))); return { v, fields: FIELDS.quest as FieldDef[], getField } },
    template: `<div class="grid gap-5 md:grid-cols-2"><div v-for="editing in [false, true]" class="grid content-start gap-4 rounded-lg bg-card p-5 sm:grid-cols-2"><DataField v-for="f in fields" :key="f.key" :field="f" :editing="editing" :model-value="getField(v, f.key)" @update:model-value="v[f.key] = $event" /></div></div>`,
  }),
}
export const Add = panel(() => newItem('quest'))
export const View = panel(() => openItem('main'))
export const Edit = panel(() => openItem('main', 'edit'))
export const ViewGear = panel(() => openItem('pc'))
export const SshSetup: StoryObj = { render: () => {
  const h = (host: string, ssh: any) => ({ host, models: [], seen: 0, version: HELPER_VERSION, paired: 0, online: true, ssh })
  app.helpers = [h('example', null), h('laptop', { user: 'me', addr: '192.168.1.5', port: 22, open: false, key: '' }), h('server', { user: 'me', addr: '192.168.1.2', port: 22, open: true, key: '' })]
  return { components: { SshDialog }, template: '<SshDialog />' }
} }
