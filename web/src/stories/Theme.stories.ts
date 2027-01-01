import type { Meta, StoryObj } from '@storybook/vue3-vite'
import Art from '@/components/Art.vue'
import { ICON_SETS } from '@/lib/icon-sets'

export default { title: 'Theme' } satisfies Meta
const PAIRS = [
  ['background', 'foreground'],
  ['card', 'card-foreground'],
  ['popover', 'popover-foreground'],
  ['primary', 'primary-foreground'],
  ['secondary', 'secondary-foreground'],
  ['muted', 'muted-foreground'],
  ['accent', 'accent-foreground'],
  ['sidebar', 'sidebar-foreground'],
  ['card', 'destructive'],
  ['card', 'success'],
  ['card', 'warning'],
]

export const Colours: StoryObj = {
  render: () => ({
    setup: () => ({ PAIRS }),
    template: `<div class="grid max-w-3xl gap-3 sm:grid-cols-3"><div v-for="[b, f] in PAIRS" class="rounded-lg border p-4" :style="{ background: 'var(--' + b + ')', color: 'var(--' + f + ')' }"><b>{{ f }}</b><p class="text-sm">on {{ b }}</p></div></div>`,
  }),
}
export const Text: StoryObj = {
  render: () => ({
    template: `<div class="grid gap-3"><h1 class="text-3xl font-bold">Page title, 30</h1><h2 class="text-lg font-bold">Section title, 18</h2><p>Normal text, 16. The quick brown fox jumps over the lazy dog.</p><p class="text-sm text-muted-foreground">Small text, 14, for details.</p></div>`,
  }),
}
const NAMES = [
  'laptop',
  'desktop',
  'server',
  'storage',
  'network',
  'domain',
  'license',
  'phone',
  'tablet',
  'watch',
  'screen',
  'television',
  'console',
  'printer',
  'other',
  'website',
  'container',
  'cron',
  'game',
  'system',
  'quest',
  'mobo',
  'cpu',
  'ram',
  'gpu',
  'igpu',
  'lgpu',
  'hdd',
  'ssd',
  'nvme',
  'usb',
  'card',
  'battery',
]
export const Drawings: StoryObj = {
  render: () => ({
    components: { Art },
    setup: () => ({ NAMES }),
    template: `<div class="grid grid-cols-[repeat(auto-fill,minmax(8rem,1fr))] gap-3"><figure v-for="n in NAMES" class="grid justify-items-center gap-2 rounded-lg bg-spot p-3"><Art :name="n" :count="n === 'ram' ? 2 : 1" class="h-20 w-28" /><figcaption class="text-sm">{{ n }}</figcaption></figure></div>`,
  }),
}
/** The same names in every set made by others. */
export const IconSets: StoryObj = {
  render: () => ({
    components: { Art },
    setup: () => ({ sets: Object.entries(ICON_SETS).map(([id, s]) => ({ id, names: Object.keys(s.icons) })) }),
    template: `<div class="grid gap-6"><section v-for="s in sets"><h2 class="mb-2 text-lg font-bold">{{ s.id }}</h2><div class="grid grid-cols-[repeat(auto-fill,minmax(8rem,1fr))] gap-3"><figure v-for="n in s.names" class="grid justify-items-center gap-2 rounded-lg bg-spot p-3"><Art :name="n" :look="s.id" class="h-20 w-28" /><figcaption class="text-sm">{{ n }}</figcaption></figure></div></section></div>`,
  }),
}
